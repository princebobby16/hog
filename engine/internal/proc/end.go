package proc

import (
	"context"
	"errors"
	"fmt"
	"io/fs"
	"os"
	"os/exec"
	"strconv"
	"strings"
	"syscall"
	"time"

	"github.com/shirou/gopsutil/v4/process"
)

// Reasons a process can't be ended. Check for them with errors.Is.
var (
	ErrProtected    = errors.New("this process is protected, because ending it could crash Windows or hog")
	ErrNotRunning   = errors.New("this process has already exited")
	ErrPIDReused    = errors.New("this PID now belongs to a different process, so refresh the list and try again")
	ErrAccessDenied = errors.New("access denied: Windows won't let hog end this process, try running hog as administrator")
	ErrWontClose    = errors.New("this process didn't accept the close request, it may need a force kill")
)

// protectedNames are lower case and without ".exe".
var protectedNames = map[string]bool{
	"csrss":    true,
	"wininit":  true,
	"winlogon": true,
	"services": true,
	"lsass":    true,
	"smss":     true,
	"svchost":  true,
	"dwm":      true,

	"hog": true, // BINARY_NAME in app/windows/CMakeLists.txt
}

// The app starts the engine, so these two PIDs are hog's own programs, whatever
// they are called.
var enginePID, appPID = int32(os.Getpid()), int32(os.Getppid())

// IsProtected reports whether a process must never be ended.
func IsProtected(pid int32, name string) bool {
	// 0 is System Idle Process and 4 is System.
	if pid <= 0 || pid == 4 || pid == enginePID || pid == appPID {
		return true
	}
	name = strings.TrimSuffix(strings.ToLower(strings.TrimSpace(name)), ".exe")
	return protectedNames[name]
}

// verify checks that a process is safe to end and is still the one the user
// picked. createdAt is Process.CreatedAt from the list they picked it from.
func verify(pid int32, createdAt int64) (*process.Process, error) {
	p, err := find(pid)
	if err != nil {
		return nil, err
	}
	name, err := p.Name()
	if err != nil {
		return nil, explain(err) // can't tell if it's protected, so refuse
	}
	if IsProtected(pid, name) {
		return nil, fmt.Errorf("%s: %w", name, ErrProtected)
	}

	// Windows gives the PIDs of exited processes to new ones. The start time
	// tells them apart.
	actual, err := p.CreateTime()
	if err != nil {
		return nil, fmt.Errorf("%s: %w", name, explain(err))
	}
	if actual != createdAt {
		return nil, ErrPIDReused
	}
	return p, nil
}

// find looks a process up in the full list. process.NewProcess is not enough:
// it opens the process to read its name, which Windows denies for many system
// processes, so we couldn't tell that they are protected.
func find(pid int32) (*process.Process, error) {
	running, err := process.Processes()
	if err != nil {
		return nil, err
	}
	for _, p := range running {
		if p.Pid == pid {
			return p, nil
		}
	}
	return nil, ErrNotRunning
}

// createNoWindow stops a console window flashing up when taskkill runs.
const createNoWindow = 0x08000000

// Close politely asks a process to exit, like clicking its X button. No error
// means the request was sent, not that the process has exited: it may still ask
// the user to save their work. Background processes usually return ErrWontClose.
func Close(pid int32, createdAt int64) error {
	if _, err := verify(pid, createdAt); err != nil {
		return err
	}

	ctx, cancel := context.WithTimeout(context.Background(), 30*time.Second)
	defer cancel()
	cmd := exec.CommandContext(ctx, "taskkill", "/PID", strconv.Itoa(int(pid)))
	cmd.SysProcAttr = &syscall.SysProcAttr{HideWindow: true, CreationFlags: createNoWindow}
	out, err := cmd.CombinedOutput()
	if ctx.Err() != nil {
		return errors.New("the close request took too long, so it may not have worked")
	}
	if err != nil {
		return closeError(err, string(out))
	}
	return nil
}

// closeError turns a taskkill failure into a clear error. taskkill exits with 1
// for most failures, so only its text says which one it was.
func closeError(err error, output string) error {
	var exit *exec.ExitError
	if !errors.As(err, &exit) {
		return fmt.Errorf("could not run taskkill: %w", err)
	}
	switch {
	case strings.Contains(strings.ToLower(output), "access is denied"):
		return ErrAccessDenied
	case exit.ExitCode() == 128:
		return ErrNotRunning
	default:
		return ErrWontClose
	}
}

// ForceKill ends a process immediately. Unsaved work in it is lost.
func ForceKill(pid int32, createdAt int64) error {
	p, err := verify(pid, createdAt)
	if err != nil {
		return err
	}
	if err := p.Kill(); err != nil {
		return explain(err)
	}
	return nil
}

// explain swaps errors from Windows and gopsutil for clearer ones.
func explain(err error) error {
	switch {
	case errors.Is(err, fs.ErrPermission), errors.Is(err, process.ErrorNotPermitted):
		return ErrAccessDenied
	case errors.Is(err, process.ErrorProcessNotRunning):
		return ErrNotRunning
	default:
		return err
	}
}
