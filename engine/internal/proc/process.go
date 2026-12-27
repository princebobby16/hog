package proc

import (
	"cmp"
	"fmt"
	"runtime"
	"slices"
	"time"

	"github.com/inhies/go-bytesize"
	"github.com/shirou/gopsutil/v4/process"
)

const (
	CpuFlag = "cpu"
	MemFlag = "mem"
)

type Process struct {
	PID         int32   `json:"pid"`
	Name        string  `json:"name"`
	MemoryUsage uint64  `json:"memoryUsage"`
	CPUUsage    float64 `json:"cpuUsage"`
	CreatedAt   int64   `json:"createdAt"`
	Protected   bool    `json:"protected"` // can't be ended, see IsProtected
}

func TimeToHumanReadable(t int64) string {
	return time.UnixMilli(t).Format("2006-01-02 15:04:05")
}

func SortList(sortType string, procs []Process) {
	slices.SortFunc(procs, func(a, b Process) int {
		switch sortType {
		case MemFlag:
			return cmp.Compare(b.MemoryUsage, a.MemoryUsage)
		case CpuFlag:
			return cmp.Compare(b.CPUUsage, a.CPUUsage)
		default:
			return cmp.Compare(b.MemoryUsage, a.MemoryUsage)
		}
	})
}

// Tracker remembers processes between refreshes. Each process object stores its
// last CPU reading, so the same objects must be reused for CPU % to work.
type Tracker struct {
	tracked map[int32]*process.Process
}

func NewTracker() *Tracker {
	return &Tracker{tracked: make(map[int32]*process.Process)}
}

// sync adds newly started processes and removes ones that have exited.
func (t *Tracker) sync() error {
	running, err := process.Processes()
	if err != nil {
		return err // keep what we have, or everything would look exited
	}

	seen := make(map[int32]bool, len(running))
	for _, p := range running {
		seen[p.Pid] = true

		// The OS can give an exited process's PID to a new one, so the start
		// time has to match too.
		old, ok := t.tracked[p.Pid]
		if !ok || !sameStart(old, p) {
			t.tracked[p.Pid] = p
		}
	}

	for pid := range t.tracked {
		if !seen[pid] {
			delete(t.tracked, pid)
		}
	}
	return nil
}

func sameStart(a, b *process.Process) bool {
	aTime, _ := a.CreateTime()
	bTime, _ := b.CreateTime()
	return aTime == bTime
}

// Refresh returns the processes running now. CPU usage is measured since the
// previous refresh, so it is 0 the first time a process is seen.
func (t *Tracker) Refresh() ([]Process, error) {
	if err := t.sync(); err != nil {
		return nil, err
	}

	numCPU := float64(runtime.NumCPU())
	procs := make([]Process, 0, len(t.tracked))
	for _, p := range t.tracked {
		pName, err := p.Name()
		if err != nil {
			continue // exited since sync
		}
		pCPU, _ := p.Percent(0)
		pCreatedAt, _ := p.CreateTime()

		// MemoryInfo returns nil for processes we aren't allowed to open.
		var memUsage uint64
		if pMemory, err := p.MemoryInfo(); err == nil && pMemory != nil {
			memUsage = pMemory.RSS
		}

		procs = append(procs, Process{
			PID:         p.Pid,
			Name:        pName,
			MemoryUsage: memUsage,
			CPUUsage:    pCPU / numCPU,
			CreatedAt:   pCreatedAt,
			Protected:   IsProtected(p.Pid, pName),
		})
	}

	return procs, nil
}

// List takes a single snapshot, measuring CPU usage over one second.
func List() ([]Process, error) {
	t := NewTracker()
	if err := t.sync(); err != nil {
		return nil, err
	}
	for _, p := range t.tracked {
		_, _ = p.Percent(0) // baseline
	}

	time.Sleep(1 * time.Second)

	return t.Refresh()
}

// FormatBytes renders a byte count in the largest fitting unit, e.g. "1.50GB".
func FormatBytes(size uint64) string {
	return bytesize.ByteSize(size).String()
}

// FormatBytesRaw does the same as FormatBytes without a library.
func FormatBytesRaw(size uint64) string {
	const unit = 1024
	if size < unit {
		return fmt.Sprintf("%dB", size)
	}

	units := []string{"KB", "MB", "GB", "TB", "PB", "EB"}
	value := float64(size) / unit
	i := 0
	for value >= unit && i < len(units)-1 {
		value /= unit
		i++
	}
	return fmt.Sprintf("%.2f%s", value, units[i])
}
