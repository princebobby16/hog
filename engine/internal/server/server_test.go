package server

import (
	"bytes"
	"encoding/json"
	"errors"
	"fmt"
	"os"
	"path/filepath"
	"strings"
	"testing"

	"hog/internal/bigfiles"
	"hog/internal/caches"
	"hog/internal/proc"
)

type rawResponse struct {
	ID     int64           `json:"id"`
	Result json.RawMessage `json:"result"`
	Error  string          `json:"error"`
}

// ask sends the lines, closes the input and returns the responses by ID.
func ask(t *testing.T, lines ...string) map[int64]rawResponse {
	t.Helper()
	var out bytes.Buffer
	if err := Serve(strings.NewReader(strings.Join(lines, "\n")), &out); err != nil {
		t.Fatal(err)
	}
	responses := make(map[int64]rawResponse)
	for line := range strings.Lines(out.String()) {
		var r rawResponse
		if err := json.Unmarshal([]byte(line), &r); err != nil {
			t.Fatalf("output is not JSON: %q", line)
		}
		responses[r.ID] = r
	}
	return responses
}

func TestServe(t *testing.T) {
	self := os.Getpid()
	got := ask(t,
		`{"id":1,"method":"ping"}`,
		``,
		`not json`,
		`{"id":2,"method":"dance"}`,
		`{"id":3,"method":"list"}`,
		`{"id":4,"method":"stats"}`,
		`{"id":5,"method":"close"}`,
		// Only hog itself is named here: it's protected, so nothing is ended.
		fmt.Sprintf(`{"id":6,"method":"forceKill","processes":[{"pid":%d,"createdAt":1}]}`, self),
		`{"id":7,"method":"ports"}`,
	)

	var ports []proc.Port
	if err := json.Unmarshal(got[7].Result, &ports); err != nil || len(ports) == 0 {
		t.Errorf("ports: %+v (%v)", got[7], err) // Windows always uses some
	}

	if len(got) != 8 {
		t.Errorf("got %d responses, want 8", len(got))
	}
	if r := got[1]; string(r.Result) != `"pong"` || r.Error != "" {
		t.Errorf("ping: %+v", r)
	}
	for id, want := range map[int64]string{0: "invalid request", 2: "unknown method", 5: "processes is empty"} {
		if !strings.Contains(got[id].Error, want) {
			t.Errorf("request %d: got error %q, want %q", id, got[id].Error, want)
		}
	}

	var procs []proc.Process
	if err := json.Unmarshal(got[3].Result, &procs); err != nil {
		t.Fatal(err)
	}
	found := false
	for _, p := range procs {
		found = found || (int(p.PID) == self && p.CreatedAt > 0)
	}
	if !found {
		t.Error("list: this process is missing")
	}

	var stats proc.SystemStats
	if err := json.Unmarshal(got[4].Result, &stats); err != nil {
		t.Fatal(err)
	}
	if stats.Memory.Total == 0 {
		t.Errorf("stats: %+v", stats)
	}

	var ended []EndResult
	if err := json.Unmarshal(got[6].Result, &ended); err != nil {
		t.Fatal(err)
	}
	if len(ended) != 1 || ended[0].OK || !strings.Contains(ended[0].Error, "protected") {
		t.Errorf("forceKill on hog itself: %+v", ended)
	}
}

func TestEndAllReportsEachProcess(t *testing.T) {
	fake := func(pid int32, _ int64) error {
		switch pid {
		case 2:
			return proc.ErrAccessDenied
		case 3:
			return proc.ErrNotRunning
		case 7:
			return errors.New("broken")
		}
		return nil
	}
	targets := []Target{{PID: 1}, {PID: 2}, {PID: 3}, {PID: 4}, {PID: 5}, {PID: 6}, {PID: 7}}
	results, err := endAll(targets, fake)
	if err != nil {
		t.Fatal(err)
	}
	for i, r := range results {
		wantOK := r.PID != 2 && r.PID != 7
		if r.PID != targets[i].PID || r.OK != wantOK || (r.Error == "") != wantOK {
			t.Errorf("result %d: %+v", i, r)
		}
	}
}

func TestScanAndClean(t *testing.T) {
	dir := t.TempDir()
	s := newServer(&bytes.Buffer{})
	s.tempDir = func() (string, error) { return dir, nil } // never the real one

	if _, err := s.handle(t.Context(), Request{Method: "clean"}); err == nil {
		t.Error("clean worked without a scan")
	}
	result, err := s.handle(t.Context(), Request{Method: "scan"})
	if err != nil {
		t.Fatal(err)
	}
	if got := result.(ScanResult); got.Dir != dir || got.Files != 0 || got.Folders == nil {
		t.Errorf("scan: got %+v", got)
	}
	if _, err := s.handle(t.Context(), Request{Method: "clean"}); err != nil {
		t.Error(err)
	}
	if _, err := s.handle(t.Context(), Request{Method: "clean"}); err == nil {
		t.Error("the same scan was used twice")
	}
}

func TestFindBig(t *testing.T) {
	dir := t.TempDir()
	s := newServer(&bytes.Buffer{})
	s.homeDir = func() (string, error) { return dir, nil }

	// Truncate sets the size without writing 50 MB.
	f, err := os.Create(filepath.Join(dir, "big.iso"))
	if err != nil {
		t.Fatal(err)
	}
	if err := f.Truncate(minBig); err != nil {
		t.Fatal(err)
	}
	f.Close()

	result, err := s.handle(t.Context(), Request{Method: "findBig"})
	if err != nil {
		t.Fatal(err)
	}
	if got := result.([]bigfiles.File); len(got) != 1 || got[0].Name != "big.iso" {
		t.Errorf("got %+v", got)
	}
	progress, err := s.handle(t.Context(), Request{Method: "progress"})
	if want := (Progress{Big: 1}); err != nil || progress != want {
		t.Errorf("progress: got %+v, %v", progress, err)
	}
	for _, index := range []int{-1, 1} {
		if _, err := s.handle(t.Context(), Request{Method: "showBig", Index: index}); err == nil {
			t.Errorf("showed index %d", index)
		}
	}
}

func TestClearCacheOnlyClearsListedItems(t *testing.T) {
	s := newServer(&bytes.Buffer{})
	s.lastCaches = []caches.Item{{ID: "docker-disk"}} // shown, but not clearable
	for _, id := range []string{"", "go-build", "docker-disk"} {
		if _, err := s.handle(t.Context(), Request{Method: "clearCache", Item: id}); err == nil {
			t.Errorf("cleared %q", id)
		}
	}
}
