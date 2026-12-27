package caches

import (
	"context"
	"errors"
	"fmt"
	"log"
	"os"
	"path/filepath"
	"strconv"
	"strings"
	"syscall"
	"time"
)

const (
	diskID      = "docker-disk"
	shrinkLimit = 40 * time.Minute
	closeLimit  = time.Minute
)

// shrinkSteps are the parts of a shrink that touch the computer, so tests can
// replace them.
type shrinkSteps struct {
	trim    func(context.Context) error // tells the file which space is empty
	stop    func(context.Context) error // closes Docker and WSL
	inUse   func(path string) error     // nil once nothing has the file open
	compact func(ctx context.Context, path string) error
	pause   time.Duration
}

// shrinkDisk makes Docker's disk file as small as what is inside it, and returns
// the space Windows got back. Nothing inside is deleted.
func shrinkDisk(ctx context.Context, path string, steps shrinkSteps) (int64, error) {
	ctx, cancel := context.WithTimeout(ctx, shrinkLimit)
	defer cancel()

	before, err := os.Stat(path)
	if err != nil {
		return 0, err
	}
	if err := steps.trim(ctx); err != nil {
		return 0, fmt.Errorf("couldn't prepare Docker's disk: %w", err)
	}
	if err := steps.stop(ctx); err != nil {
		return 0, fmt.Errorf("couldn't close Docker: %w", err)
	}

	// Closing takes a moment. Never touch the file while something has it open.
	deadline := time.Now().Add(closeLimit)
	for steps.inUse(path) != nil {
		if time.Now().After(deadline) {
			return 0, errors.New("Docker's disk is still in use. Quit Docker Desktop and try again")
		}
		select {
		case <-ctx.Done():
			return 0, ctx.Err()
		case <-time.After(steps.pause):
		}
	}

	if err := steps.compact(ctx, path); err != nil {
		return 0, err
	}
	after, err := os.Stat(path)
	if err != nil {
		return 0, err
	}
	return max(0, before.Size()-after.Size()), nil
}

func realSteps() shrinkSteps {
	return shrinkSteps{trim: trimDisk, stop: stopDocker, inUse: openAlone, compact: compactDisk, pause: time.Second}
}

// trimScript refuses to run unless Docker's disk is connected. Otherwise it would
// trim nothing and still report success.
const trimScript = `grep -q ' /mnt/docker-desktop-disk ext4 ' /proc/mounts || exit 4
/sbin/fstrim -v /mnt/docker-desktop-disk`

func trimDisk(ctx context.Context) error {
	if !dockerRunning() {
		return errors.New("start Docker first, then scan again")
	}
	ctx, cancel := context.WithTimeout(ctx, 5*time.Minute)
	defer cancel()

	// With no containers, Docker puts its system to sleep and disconnects the
	// disk. Asking for a report wakes it, but that takes a moment.
	var err error
	for range 10 {
		if _, err = dockerReport(ctx); err == nil {
			var out string
			out, err = run(ctx, "wsl", "-d", "docker-desktop", "-u", "root", "-e", "/bin/sh", "-c", trimScript)
			if err == nil {
				log.Print("shrink: ", strings.TrimSpace(out))
				return nil
			}
		}
		select {
		case <-ctx.Done():
			return ctx.Err()
		case <-time.After(3 * time.Second):
		}
	}
	return fmt.Errorf("Docker's disk isn't ready: %w", err)
}

func stopDocker(ctx context.Context) error {
	if _, err := run(ctx, "docker", "desktop", "stop", "--timeout", "120"); err != nil {
		return err
	}
	// Every WSL system shares one virtual machine, and it holds the file open.
	_, err := run(ctx, "wsl", "--shutdown")
	return err
}

// openAlone succeeds only if no other program has the file open.
func openAlone(path string) error {
	name, err := syscall.UTF16PtrFromString(path)
	if err != nil {
		return err
	}
	const shareNothing = 0
	file, err := syscall.CreateFile(name, syscall.GENERIC_READ|syscall.GENERIC_WRITE, shareNothing, nil, syscall.OPEN_EXISTING, syscall.FILE_ATTRIBUTE_NORMAL, 0)
	if err != nil {
		return err
	}
	return syscall.CloseHandle(file)
}

// compactDisk runs Windows' own disk tool. It needs administrator permission, so
// Windows asks the user first.
func compactDisk(ctx context.Context, path string) error {
	script, err := compactScript(path)
	if err != nil {
		return err
	}
	file, err := os.CreateTemp("", "hog-shrink-*.txt")
	if err != nil {
		return err
	}
	defer os.Remove(file.Name())
	_, err = file.WriteString(script)
	if err := errors.Join(err, file.Close()); err != nil {
		return err
	}

	tool := filepath.Join(os.Getenv("SystemRoot"), "System32", "diskpart.exe")
	out, err := run(ctx, "powershell", "-NoProfile", "-NonInteractive", "-Command", elevate(tool, file.Name()))
	if err != nil {
		return err
	}
	return compactResult(out)
}

const declined = "declined"

func compactResult(out string) error {
	switch out = strings.TrimSpace(out); out {
	case "0":
		return nil
	case declined:
		return errors.New("Windows wasn't given permission, so nothing changed. Docker is closed")
	default:
		if _, err := strconv.Atoi(out); err != nil {
			log.Printf("shrink: unexpected answer %q", out)
		}
		return fmt.Errorf("Windows couldn't shrink the file (diskpart said %s)", out)
	}
}

func compactScript(path string) (string, error) {
	for _, c := range path {
		if c < ' ' || c > '~' || c == '"' {
			return "", errors.New("diskpart can't read the path to Docker's disk")
		}
	}
	return "select vdisk file=\"" + path + "\"\r\ncompact vdisk\r\n", nil
}

// elevate prints diskpart's exit code, or "declined" if the user said no.
func elevate(tool, script string) string {
	quote := func(s string) string { return "'" + strings.ReplaceAll(s, "'", "''") + "'" }
	return fmt.Sprintf(
		`$ErrorActionPreference = 'Stop'; try { $p = Start-Process -FilePath %s -ArgumentList %s -Verb RunAs -WindowStyle Hidden -Wait -PassThru; $p.ExitCode } catch { '%s' }`,
		quote(tool), quote(`/s "`+script+`"`), declined)
}
