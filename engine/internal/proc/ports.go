package proc

import (
	"cmp"
	"net/netip"
	"slices"

	"github.com/shirou/gopsutil/v4/net"
	"github.com/shirou/gopsutil/v4/process"
)

// Port is a TCP port that a process is waiting for connections on.
type Port struct {
	Port      uint32 `json:"port"`
	PID       int32  `json:"pid"`
	CreatedAt int64  `json:"createdAt"` // with PID, says exactly which process
	Network   bool   `json:"network"`   // false if only this computer can connect
}

// Ports returns the TCP ports in use, lowest first.
func Ports() ([]Port, error) {
	conns, err := net.Connections("tcp")
	if err != nil {
		return nil, err
	}
	ports := listening(conns)
	started := make(map[int32]int64)
	for i, p := range ports {
		at, ok := started[p.PID]
		if !ok {
			at, _ = (&process.Process{Pid: p.PID}).CreateTime() // 0 if Windows won't say
			started[p.PID] = at
		}
		ports[i].CreatedAt = at
	}
	return ports, nil
}

// listening picks out the ports waiting for connections. A program often opens
// the same port twice, for IPv4 and IPv6, and that counts once.
func listening(conns []net.ConnectionStat) []Port {
	type key struct {
		port uint32
		pid  int32
	}
	found := make(map[key]bool) // whether the network can connect
	for _, c := range conns {
		if c.Status != "LISTEN" {
			continue
		}
		ip, err := netip.ParseAddr(c.Laddr.IP)
		local := err == nil && ip.Unmap().IsLoopback()
		k := key{c.Laddr.Port, c.Pid}
		found[k] = found[k] || !local
	}

	ports := make([]Port, 0, len(found))
	for k, network := range found {
		ports = append(ports, Port{Port: k.port, PID: k.pid, Network: network})
	}
	slices.SortFunc(ports, func(a, b Port) int {
		return cmp.Or(cmp.Compare(a.Port, b.Port), cmp.Compare(a.PID, b.PID))
	})
	return ports
}
