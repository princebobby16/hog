package proc

import (
	"cmp"
	"os"
	"time"

	"github.com/shirou/gopsutil/v4/cpu"
	"github.com/shirou/gopsutil/v4/disk"
	"github.com/shirou/gopsutil/v4/mem"
	"github.com/shirou/gopsutil/v4/net"
)

// SystemStats holds usage totals for the whole computer.
type SystemStats struct {
	CPU     CPUStats     `json:"cpu"`
	Memory  MemoryStats  `json:"memory"`
	Disk    DiskStats    `json:"disk"`
	Network NetworkStats `json:"network"`
}

type CPUStats struct {
	Percent float64 `json:"percent"`
}

// MemoryStats sizes are in bytes.
type MemoryStats struct {
	Used    uint64  `json:"used"`
	Free    uint64  `json:"free"`
	Total   uint64  `json:"total"`
	Percent float64 `json:"percent"`
}

// DiskStats sizes are in bytes.
type DiskStats struct {
	Used    uint64  `json:"used"`
	Free    uint64  `json:"free"`
	Total   uint64  `json:"total"`
	Percent float64 `json:"percent"`
}

// NetworkStats counts bytes since the computer started, not current speed.
type NetworkStats struct {
	BytesSent     uint64 `json:"bytesSent"`
	BytesReceived uint64 `json:"bytesReceived"`
}

// Stats returns usage totals for the whole computer. It takes about a second,
// because CPU usage is measured between two readings.
func Stats() (*SystemStats, error) {
	cpuPercent, err := cpu.Percent(time.Second, false)
	if err != nil {
		return nil, err
	}

	memory, err := mem.VirtualMemory()
	if err != nil {
		return nil, err
	}

	network, err := net.IOCounters(false)
	if err != nil {
		return nil, err
	}

	// The Windows drive, wherever hog itself was started from.
	diskUsage, err := disk.Usage(cmp.Or(os.Getenv("SystemDrive"), "C:") + `\`)
	if err != nil {
		return nil, err
	}

	return &SystemStats{
		CPU: CPUStats{
			Percent: cpuPercent[0],
		},
		Memory: MemoryStats{
			Used:    memory.Used,
			Free:    memory.Available,
			Total:   memory.Total,
			Percent: memory.UsedPercent,
		},
		Disk: DiskStats{
			Used:    diskUsage.Used,
			Free:    diskUsage.Free,
			Total:   diskUsage.Total,
			Percent: diskUsage.UsedPercent,
		},
		Network: NetworkStats{
			BytesSent:     network[0].BytesSent,
			BytesReceived: network[0].BytesRecv,
		},
	}, nil
}
