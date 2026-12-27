package proc

import (
	stdnet "net"
	"os"
	"slices"
	"testing"

	"github.com/shirou/gopsutil/v4/net"
	"github.com/shirou/gopsutil/v4/process"
)

func TestPortsFindsOurOwn(t *testing.T) {
	l, err := stdnet.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	defer l.Close()

	pid := int32(os.Getpid())
	self, err := process.NewProcess(pid)
	if err != nil {
		t.Fatal(err)
	}
	createdAt, err := self.CreateTime()
	if err != nil {
		t.Fatal(err)
	}

	ports, err := Ports()
	if err != nil {
		t.Fatal(err)
	}
	want := Port{Port: uint32(l.Addr().(*stdnet.TCPAddr).Port), PID: pid, CreatedAt: createdAt}
	if !slices.Contains(ports, want) {
		t.Errorf("%+v is missing from %+v", want, ports)
	}
}

func TestListening(t *testing.T) {
	conn := func(status, ip string, port uint32, pid int32) net.ConnectionStat {
		return net.ConnectionStat{Status: status, Laddr: net.Addr{IP: ip, Port: port}, Pid: pid}
	}
	got := listening([]net.ConnectionStat{
		conn("LISTEN", "127.0.0.1", 8080, 2),
		conn("LISTEN", "::1", 8080, 2), // the same program again
		conn("ESTABLISHED", "10.0.0.5", 50000, 3),
		conn("LISTEN", "127.0.0.1", 3000, 4),
		conn("LISTEN", "::", 3000, 4), // so the network can connect after all
		conn("LISTEN", "0.0.0.0", 3000, 1),
	})
	want := []Port{
		{Port: 3000, PID: 1, Network: true},
		{Port: 3000, PID: 4, Network: true},
		{Port: 8080, PID: 2},
	}
	if !slices.Equal(got, want) {
		t.Errorf("got %+v, want %+v", got, want)
	}
}
