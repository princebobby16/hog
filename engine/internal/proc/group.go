package proc

import (
	"cmp"
	"slices"
)

// AppGroup is the combined usage of every process with the same name.
type AppGroup struct {
	Name        string
	Count       int
	MemoryUsage uint64
	CPUUsage    float64
}

// Group combines processes with the same name. The result is in no particular
// order, so sort it with SortGroups.
func Group(procs []Process) []AppGroup {
	byName := make(map[string]*AppGroup)
	for _, p := range procs {
		g, ok := byName[p.Name]
		if !ok {
			g = &AppGroup{Name: p.Name}
			byName[p.Name] = g
		}
		g.Count++
		g.MemoryUsage += p.MemoryUsage
		g.CPUUsage += p.CPUUsage
	}

	groups := make([]AppGroup, 0, len(byName))
	for _, g := range byName {
		groups = append(groups, *g)
	}
	return groups
}

// SortGroups puts the biggest users first. Ties are ordered by name, so rows
// don't jump around between runs.
func SortGroups(sortType string, groups []AppGroup) {
	slices.SortFunc(groups, func(a, b AppGroup) int {
		byUsage := cmp.Compare(b.MemoryUsage, a.MemoryUsage)
		if sortType == CpuFlag {
			byUsage = cmp.Compare(b.CPUUsage, a.CPUUsage)
		}
		return cmp.Or(byUsage, cmp.Compare(a.Name, b.Name))
	})
}
