package proc

import (
	"os"
	"os/exec"
	"slices"
	"testing"
)

func TestRefreshRemovesExitedProcesses(t *testing.T) {
	child := exec.Command("ping", "-n", "60", "127.0.0.1") // runs for a minute
	if err := child.Start(); err != nil {
		t.Fatal(err)
	}
	defer child.Process.Kill()

	childPID, ownPID := int32(child.Process.Pid), int32(os.Getpid())
	has := func(procs []Process, pid int32) bool {
		return slices.ContainsFunc(procs, func(p Process) bool { return p.PID == pid })
	}

	tr := NewTracker()
	procs, err := tr.Refresh()
	if err != nil {
		t.Fatal(err)
	}
	if !has(procs, childPID) {
		t.Fatal("running child is missing")
	}
	self := tr.tracked[ownPID]

	if err := child.Process.Kill(); err != nil {
		t.Fatal(err)
	}
	_ = child.Wait()

	procs, err = tr.Refresh()
	if err != nil {
		t.Fatal(err)
	}
	if _, ok := tr.tracked[childPID]; ok || has(procs, childPID) {
		t.Error("exited child is still listed")
	}
	if self == nil || tr.tracked[ownPID] != self {
		t.Error("running process lost its saved CPU reading")
	}
}
