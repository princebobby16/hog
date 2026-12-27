package proc

import (
	"errors"
	"fmt"
	"os"
	"os/exec"
	"syscall"
	"testing"
	"time"

	"github.com/shirou/gopsutil/v4/process"
)

func TestIsProtected(t *testing.T) {
	tests := []struct {
		pid  int32
		name string
		want bool
	}{
		{0, "System Idle Process", true},
		{4, "System", true},
		{-1, "", true},
		{int32(os.Getpid()), "anything.exe", true},
		{int32(os.Getppid()), "anything.exe", true},
		{100, "csrss.exe", true},
		{100, "wininit.exe", true},
		{100, "winlogon.exe", true},
		{100, "services.exe", true},
		{100, "lsass.exe", true},
		{100, "smss.exe", true},
		{100, "svchost.exe", true},
		{100, "dwm.exe", true},
		{100, "hog.exe", true},
		{100, "SVCHOST.EXE", true},
		{100, "lsass", true},
		{100, "chrome.exe", false},
		{100, "app.exe", false},
		{100, "services.exe.exe", false},
		{100, "", false},
	}
	for _, tt := range tests {
		if got := IsProtected(tt.pid, tt.name); got != tt.want {
			t.Errorf("IsProtected(%d, %q) = %v, want %v", tt.pid, tt.name, got, tt.want)
		}
	}
}

// startChild runs a throwaway process, so tests never end a real one.
func startChild(t *testing.T) (pid int32, createdAt int64, exited <-chan struct{}) {
	t.Helper()
	child := exec.Command("ping", "-n", "60", "127.0.0.1") // runs for a minute
	if err := child.Start(); err != nil {
		t.Fatal(err)
	}
	done := make(chan struct{})
	go func() { _ = child.Wait(); close(done) }()
	t.Cleanup(func() { _ = child.Process.Kill(); <-done })

	pid = int32(child.Process.Pid)
	p, err := process.NewProcess(pid)
	if err != nil {
		t.Fatal(err)
	}
	createdAt, err = p.CreateTime()
	if err != nil {
		t.Fatal(err)
	}
	return pid, createdAt, done
}

func isRunning(exited <-chan struct{}) bool {
	select {
	case <-exited:
		return false
	case <-time.After(200 * time.Millisecond):
		return true
	}
}

func TestEndingRefusesUnsafeProcesses(t *testing.T) {
	pid, createdAt, exited := startChild(t)

	if _, err := verify(pid, createdAt); err != nil {
		t.Errorf("verify refused a normal process: %v", err)
	}
	for name, end := range map[string]func(int32, int64) error{"Close": Close, "ForceKill": ForceKill} {
		if err := end(pid, createdAt-1); !errors.Is(err, ErrPIDReused) {
			t.Errorf("%s with an old start time: got %v", name, err)
		}
		if err := end(pid, 0); !errors.Is(err, ErrPIDReused) {
			t.Errorf("%s with an unknown start time: got %v", name, err)
		}
		if err := end(int32(os.Getpid()), 0); !errors.Is(err, ErrProtected) {
			t.Errorf("%s on hog itself: got %v", name, err)
		}
	}
	if !isRunning(exited) {
		t.Error("a refused process was ended anyway")
	}
}

func TestVerifyProtectsRealSystemProcess(t *testing.T) {
	procs, err := process.Processes()
	if err != nil {
		t.Fatal(err)
	}
	for _, p := range procs {
		if name, _ := p.Name(); name == "lsass.exe" {
			// Only verify: never call Close or ForceKill on a real process.
			if _, err := verify(p.Pid, 0); !errors.Is(err, ErrProtected) {
				t.Errorf("got %v, want ErrProtected", err)
			}
			return
		}
	}
	t.Skip("lsass.exe not found")
}

func TestForceKill(t *testing.T) {
	pid, createdAt, exited := startChild(t)

	if err := ForceKill(pid, createdAt); err != nil {
		t.Fatal(err)
	}
	select {
	case <-exited:
	case <-time.After(5 * time.Second):
		t.Fatal("process is still running")
	}
	if err := ForceKill(pid, createdAt); !errors.Is(err, ErrNotRunning) && !errors.Is(err, ErrPIDReused) {
		t.Errorf("second kill: got %v", err)
	}
}

func TestCloseBackgroundProcess(t *testing.T) {
	pid, createdAt, exited := startChild(t)

	if err := Close(pid, createdAt); !errors.Is(err, ErrWontClose) {
		t.Errorf("got %v, want ErrWontClose", err)
	}
	if !isRunning(exited) {
		t.Error("background process exited")
	}
}

func TestAccessDeniedMessage(t *testing.T) {
	const windowsAccessDenied = syscall.Errno(5)
	if err := explain(fmt.Errorf("open: %w", windowsAccessDenied)); !errors.Is(err, ErrAccessDenied) {
		t.Errorf("explain: got %v", err)
	}

	failed := exec.Command("cmd", "/c", "exit 1").Run()
	if err := closeError(failed, "ERROR: ... Reason: Access is denied."); !errors.Is(err, ErrAccessDenied) {
		t.Errorf("closeError: got %v", err)
	}
}
