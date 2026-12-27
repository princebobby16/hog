// Package server lets another program, such as the Flutter app, use hog by
// sending one JSON request per line and reading one JSON response per line.
package server

import (
	"bufio"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"log"
	"os"
	"sync"
	"sync/atomic"

	"hog/internal/bigfiles"
	"hog/internal/caches"
	"hog/internal/cleanup"
	"hog/internal/proc"
)

const (
	maxLine = 1 << 20 // bytes in one request
	maxEnds = 4       // processes one request ends at the same time

	maxFolders = 50
	maxBig     = 100
	minBig     = 50 << 20 // bytes
)

// Request is one line of input.
type Request struct {
	ID        int64    `json:"id"` // start at 1: 0 is used when a request can't be read
	Method    string   `json:"method"`
	Processes []Target `json:"processes,omitempty"` // for close and forceKill
	Item      string   `json:"item,omitempty"`      // for clearCache: an id from findCaches
	Index     int      `json:"index"`               // for showBig: a place in the last findBig result
}

// Target is a process to end. Copy both values from a list result: together
// they make sure the PID hasn't been reused.
type Target struct {
	PID       int32 `json:"pid"`
	CreatedAt int64 `json:"createdAt"`
}

// Response is one line of output. Responses can arrive in a different order
// from the requests, so match them by ID.
type Response struct {
	ID     int64  `json:"id"`
	Result any    `json:"result,omitempty"`
	Error  string `json:"error,omitempty"`
}

// EndResult says what happened to one Target.
type EndResult struct {
	PID   int32  `json:"pid"`
	OK    bool   `json:"ok"`
	Error string `json:"error,omitempty"`
}

type server struct {
	outMu sync.Mutex // one response is written at a time
	out   io.Writer

	trackerMu sync.Mutex // Tracker can't be used by two requests at once
	tracker   *proc.Tracker

	cleanupMu sync.Mutex // one scan or clean runs at a time
	lastScan  *cleanup.Found
	tempDir   func() (string, error) // replaced in tests

	bigMu   sync.Mutex // one search for big files runs at a time
	big     []bigfiles.File
	homeDir func() (string, error) // replaced in tests

	cachesMu   sync.Mutex // one look or clear runs at a time
	lastCaches []caches.Item

	tempSeen, bigSeen atomic.Int64 // files checked by the current scans
}

// ScanResult is the answer to scan.
type ScanResult struct {
	Dir   string `json:"dir"`
	Files int    `json:"files"`
	Size  int64  `json:"size"`

	Folders []cleanup.Folder `json:"folders"` // the largest ones
}

// Progress is how many files the current scans have checked.
type Progress struct {
	Temp int64 `json:"temp"`
	Big  int64 `json:"big"`
}

// Serve answers requests until in is closed, then finishes the ones already
// started and returns. Only responses are written to out. Logs go to stderr,
// which is where the log package writes.
func Serve(in io.Reader, out io.Writer) error {
	return newServer(out).serve(in)
}

func newServer(out io.Writer) *server {
	return &server{out: out, tracker: proc.NewTracker(), tempDir: cleanup.TempDir, homeDir: os.UserHomeDir}
}

func (s *server) serve(in io.Reader) error {

	// Take a first CPU reading, so the first list has something to compare with.
	if _, err := s.list(); err != nil {
		log.Printf("first refresh: %v", err)
	}

	// Each request gets its own goroutine, so a slow close doesn't hold up list.
	var running sync.WaitGroup
	defer running.Wait()

	// A search for big files can take minutes, so don't finish it once the app has
	// gone. Deferred calls run last to first: this stops it before the wait.
	ctx, stop := context.WithCancel(context.Background())
	defer stop()

	lines := bufio.NewScanner(in)
	lines.Buffer(nil, maxLine)
	for lines.Scan() {
		if len(lines.Bytes()) == 0 {
			continue
		}
		var req Request
		if err := json.Unmarshal(lines.Bytes(), &req); err != nil {
			s.send(Response{Error: "invalid request: " + err.Error()})
			continue
		}
		running.Go(func() { s.answer(ctx, req) })
	}
	if err := lines.Err(); err != nil {
		return fmt.Errorf("reading requests: %w", err)
	}
	return nil
}

func (s *server) answer(ctx context.Context, req Request) {
	result, err := s.handle(ctx, req)
	if err != nil {
		log.Printf("request %d (%s): %v", req.ID, req.Method, err)
		s.send(Response{ID: req.ID, Error: err.Error()})
		return
	}
	s.send(Response{ID: req.ID, Result: result})
}

func (s *server) handle(ctx context.Context, req Request) (any, error) {
	switch req.Method {
	case "ping":
		return "pong", nil
	case "list":
		return s.list()
	case "stats":
		return proc.Stats()
	case "ports":
		return proc.Ports()
	case "close":
		return endAll(req.Processes, proc.Close)
	case "forceKill":
		return endAll(req.Processes, proc.ForceKill)
	case "scan":
		return s.scan()
	case "clean":
		return s.clean()
	case "findBig":
		return s.findBig(ctx)
	case "showBig":
		return s.showBig(req.Index)
	case "findCaches":
		return s.findCaches(ctx), nil
	case "clearCache":
		return s.clearCache(ctx, req.Item)
	case "progress":
		return Progress{Temp: s.tempSeen.Load(), Big: s.bigSeen.Load()}, nil
	default:
		return nil, fmt.Errorf("unknown method %q", req.Method)
	}
}

func (s *server) list() ([]proc.Process, error) {
	s.trackerMu.Lock()
	defer s.trackerMu.Unlock()
	return s.tracker.Refresh()
}

func (s *server) scan() (ScanResult, error) {
	s.cleanupMu.Lock()
	defer s.cleanupMu.Unlock()

	s.lastScan = nil
	s.tempSeen.Store(0)
	dir, err := s.tempDir()
	if err != nil {
		return ScanResult{}, err
	}
	found, err := cleanup.Scan(dir, &s.tempSeen)
	if err != nil {
		return ScanResult{}, err
	}
	s.lastScan = found
	folders := found.Folders()
	return ScanResult{
		Dir:     found.Dir,
		Files:   found.Count(),
		Size:    found.Size,
		Folders: folders[:min(maxFolders, len(folders))],
	}, nil
}

// findBig lists the largest files in the user's folder.
func (s *server) findBig(ctx context.Context) ([]bigfiles.File, error) {
	s.bigMu.Lock()
	defer s.bigMu.Unlock()

	s.big = nil
	s.bigSeen.Store(0)
	dir, err := s.homeDir()
	if err != nil {
		return nil, err
	}
	s.big, err = bigfiles.Find(ctx, dir, minBig, maxBig, &s.bigSeen)
	return s.big, err
}

func (s *server) findCaches(ctx context.Context) []caches.Item {
	s.cachesMu.Lock()
	defer s.cachesMu.Unlock()
	s.lastCaches = caches.Find(ctx)
	return s.lastCaches
}

// clearCache clears one item the app has already been shown, and returns the
// space it gave back.
func (s *server) clearCache(ctx context.Context, id string) (int64, error) {
	s.cachesMu.Lock()
	defer s.cachesMu.Unlock()
	for _, item := range s.lastCaches {
		if item.ID == id && item.Clearable {
			return caches.Clear(ctx, id)
		}
	}
	return 0, errors.New("that isn't in the last scan")
}

// showBig opens the folder of a file findBig found. Like clean, it takes no
// paths.
func (s *server) showBig(index int) (string, error) {
	s.bigMu.Lock()
	defer s.bigMu.Unlock()

	if index < 0 || index >= len(s.big) {
		return "", errors.New("that file isn't in the last search")
	}
	return "shown", bigfiles.Show(s.big[index])
}

// clean deletes what the last scan found. It takes no paths, so a request can
// never choose what gets deleted, and each scan can be used only once.
func (s *server) clean() (cleanup.Deleted, error) {
	s.cleanupMu.Lock()
	defer s.cleanupMu.Unlock()

	if s.lastScan == nil {
		return cleanup.Deleted{}, errors.New("scan before cleaning")
	}
	found := s.lastScan
	s.lastScan = nil
	return cleanup.Delete(found)
}

// endAll runs end on every target and returns the results in the same order.
// One failure doesn't stop the others.
func endAll(targets []Target, end func(pid int32, createdAt int64) error) ([]EndResult, error) {
	if len(targets) == 0 {
		return nil, errors.New("processes is empty")
	}

	results := make([]EndResult, len(targets))
	slots := make(chan struct{}, maxEnds)
	var running sync.WaitGroup
	for i, target := range targets {
		slots <- struct{}{}
		running.Go(func() {
			defer func() { <-slots }()
			err := end(target.PID, target.CreatedAt)
			results[i] = EndResult{PID: target.PID, OK: true}
			// Already gone is what the user wanted. It's common in groups, where
			// ending the main process takes the others with it.
			if err != nil && !errors.Is(err, proc.ErrNotRunning) {
				results[i].OK = false
				results[i].Error = err.Error()
			}
		})
	}
	running.Wait()
	return results, nil
}

func (s *server) send(resp Response) {
	line, err := json.Marshal(resp)
	if err != nil {
		log.Printf("request %d: %v", resp.ID, err)
		line, _ = json.Marshal(Response{ID: resp.ID, Error: "could not write the result as JSON"})
	}

	s.outMu.Lock()
	defer s.outMu.Unlock()
	if _, err = s.out.Write(append(line, '\n')); err != nil {
		log.Printf("writing response: %v", err)
	}
}
