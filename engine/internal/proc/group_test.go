package proc

import (
	"slices"
	"testing"
)

func TestGroup(t *testing.T) {
	groups := Group([]Process{
		{PID: 1, Name: "chrome.exe", MemoryUsage: 300, CPUUsage: 5},
		{PID: 2, Name: "slack.exe", MemoryUsage: 150, CPUUsage: 10},
		{PID: 3, Name: "chrome.exe", MemoryUsage: 200, CPUUsage: 3},
	})
	chrome := AppGroup{Name: "chrome.exe", Count: 2, MemoryUsage: 500, CPUUsage: 8}
	slack := AppGroup{Name: "slack.exe", Count: 1, MemoryUsage: 150, CPUUsage: 10}

	SortGroups(MemFlag, groups)
	if want := []AppGroup{chrome, slack}; !slices.Equal(groups, want) {
		t.Errorf("by memory: got %+v, want %+v", groups, want)
	}
	SortGroups(CpuFlag, groups)
	if want := []AppGroup{slack, chrome}; !slices.Equal(groups, want) {
		t.Errorf("by cpu: got %+v, want %+v", groups, want)
	}
	if got := Group(nil); len(got) != 0 {
		t.Errorf("no processes: got %+v", got)
	}
}
