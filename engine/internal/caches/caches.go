// Package caches measures and clears things programs can make again: build
// caches, logs, crash reports and what Docker no longer uses. The list is fixed, so nothing outside can
// choose what gets deleted.
package caches

import (
	"context"
	"errors"
	"fmt"
	"io/fs"
	"log"
	"os"
	"os/exec"
	"path/filepath"
	"slices"
	"strconv"
	"strings"
	"sync"
	"sync/atomic"
	"syscall"
	"time"

	"hog/internal/walk"
)

// Item is one thing that can be cleared.
type Item struct {
	ID        string `json:"id"`
	Name      string `json:"name"`
	Detail    string `json:"detail"`
	Size      int64  `json:"size"`
	Clearable bool   `json:"clearable"`
	Warning   string `json:"warning"` // shown when asking to confirm
	Shrink    bool   `json:"shrink"`  // clearing makes it smaller and deletes nothing
}

type cache struct {
	Item
	size  func(context.Context) (int64, error)
	clear func(context.Context) error

	// about is optional. It replaces Detail with something counted.
	about func() string

	// blocked is optional. It says what to do instead when clearing can't work,
	// or returns "".
	blocked func() string
}

// errNotFound means the computer doesn't have this item.
var errNotFound = errors.New("not found")

const (
	measureLimit = 5 * time.Minute // a cache can hold hundreds of thousands of files
	clearLimit   = 10 * time.Minute
	minShrink    = 3 << 30 // Docker always needs a little room of its own
)

func all() []cache {
	// Every Docker item reads the same report, so ask for it once.
	report := sync.OnceValues(func() (map[string]usage, error) { return dockerUsage(context.Background()) })
	unused := func(kind string) func(context.Context) (int64, error) {
		return func(context.Context) (int64, error) {
			kinds, err := report()
			return kinds[kind].unused, err
		}
	}
	local := os.Getenv("LOCALAPPDATA")
	dumps := filepath.Join(local, "CrashDumps")
	count := func(kind string, detail func(usage) string) func() string {
		return func() string {
			kinds, _ := report() // measured already, so it worked
			return detail(kinds[kind])
		}
	}
	list := []cache{
		{
			Item:  Item{ID: "docker-logs", Name: "Docker logs", Detail: "What your containers have printed"},
			size:  dockerLogsSize,
			clear: clearDockerLogs,
		},
		{
			Item: Item{ID: "docker-images", Name: "Docker unused images", Detail: "No container uses them",
				Warning: "You'd need to download or build them again."},
			size:  unused("Images"),
			about: count("Images", imagesDetail),
			clear: dockerRun("image", "prune", "--all", "--force"),
		},
		{
			Item: Item{ID: "docker-containers", Name: "Docker stopped containers", Detail: "Running containers are kept",
				Warning: "Anything saved inside them is lost."},
			size:  unused("Containers"),
			about: count("Containers", containersDetail),
			clear: dockerRun("container", "prune", "--force"),
		},
		{
			Item:  Item{ID: "docker-build", Name: "Docker build cache", Detail: "Image builds are slower next time"},
			size:  unused("Build Cache"),
			clear: dockerRun("builder", "prune", "--all", "--force"),
		},
		{
			Item: Item{ID: "go-build", Name: "Go build cache", Detail: "Go builds are slower next time"},
			size: func(ctx context.Context) (int64, error) {
				dir, err := run(ctx, "go", "env", "GOCACHE")
				if err != nil {
					return 0, err
				}
				return dirSize(ctx, strings.TrimSpace(dir))
			},
			clear: func(ctx context.Context) error {
				_, err := run(ctx, "go", "clean", "-cache")
				return err
			},
		},
		{
			Item: Item{ID: "npm", Name: "npm cache", Detail: "Packages download again when needed"},
			size: func(ctx context.Context) (int64, error) {
				dir, err := run(ctx, "npm", "config", "get", "cache")
				if err != nil {
					return 0, err
				}
				return dirSize(ctx, filepath.Join(strings.TrimSpace(dir), "_cacache"))
			},
			clear: func(ctx context.Context) error {
				_, err := run(ctx, "npm", "cache", "clean", "--force")
				return err
			},
		},
		{
			Item: Item{ID: "crash-reports", Name: "Crash reports", Detail: "Saved when programs crashed"},
			size: func(context.Context) (int64, error) {
				return eachDump(dumps, func(*os.Root, string) error { return nil })
			},
			clear: func(context.Context) error {
				_, err := eachDump(dumps, func(root *os.Root, name string) error { return root.Remove(name) })
				return err
			},
		},
	}
	return append(list, browserCaches(local)...)
}

// Find measures every item this computer has. It changes nothing.
func Find(ctx context.Context) []Item {
	ctx, cancel := context.WithTimeout(ctx, measureLimit)
	defer cancel()

	list := all()
	var kinds map[string]usage
	var wg sync.WaitGroup
	if dockerRunning() {
		wg.Go(func() {
			var err error
			if kinds, err = dockerUsage(ctx); err != nil {
				log.Print("caches: ", err)
			}
		})
		volumes, err := volumeCaches(ctx)
		if err != nil {
			log.Print("caches: ", err)
		}
		list = append(list, volumes...)
	}
	items := measure(ctx, list)
	wg.Wait()

	disk, ok := dockerDisk()
	if !ok {
		return items
	}
	disk.Name = "Docker's disk file"
	switch {
	case kinds != nil:
		var inside int64
		for _, kind := range kinds {
			inside += kind.total
		}
		disk.Detail = fmt.Sprintf("%.1f GB inside: %s, %s, %s", float64(inside)/(1<<30),
			plural(kinds["Images"].count, "image", "images"),
			plural(kinds["Containers"].count, "container", "containers"),
			plural(kinds["Local Volumes"].count, "volume", "volumes"))
		if disk.Size-inside > minShrink {
			disk.Clearable, disk.Shrink = true, true
			disk.Warning = "Docker and WSL will close. Nothing inside is deleted."
		}
	case dockerRunning():
		disk.Detail = "Docker didn't answer. Scan again to see each part"
	default:
		disk.Detail = "Start Docker, then scan again to see each part"
	}
	return append(items, disk)
}

func measure(ctx context.Context, list []cache) []Item {
	sizes := make([]int64, len(list))
	errs := make([]error, len(list))
	var wg sync.WaitGroup
	for i, c := range list {
		wg.Go(func() { sizes[i], errs[i] = c.size(ctx) })
	}
	wg.Wait()

	items := []Item{}
	for i, c := range list {
		if errs[i] != nil && !errors.Is(errs[i], errNotFound) {
			log.Printf("caches: %s: %v", c.ID, errs[i])
		}
		empty := sizes[i] == 0
		if errs[i] != nil || empty && !strings.HasPrefix(c.ID, "docker-") {
			continue // not installed, not running or already empty
		}
		item := c.Item
		item.Size = sizes[i]
		item.Clearable = !empty
		if empty { // still listed, so it's clear that Docker was checked
			item.Detail = "Empty, nothing to clear"
		}
		if c.about != nil {
			item.Detail = c.about()
		}
		if !empty && c.blocked != nil {
			if advice := c.blocked(); advice != "" {
				item.Clearable, item.Detail = false, advice
			}
		}
		items = append(items, item)
	}
	return items
}

// Clear empties one item and returns the space it gave back.
func Clear(ctx context.Context, id string) (int64, error) {
	if id == diskID {
		return shrinkDisk(ctx, dockerDiskPath(), realSteps())
	}
	if !strings.HasPrefix(id, volumePrefix) {
		return clearFrom(ctx, all, id)
	}
	return clearFrom(ctx, func() []cache {
		volumes, _ := volumeCaches(ctx)
		return volumes
	}, id)
}

func clearFrom(ctx context.Context, list func() []cache, id string) (int64, error) {
	ctx, cancel := context.WithTimeout(ctx, clearLimit)
	defer cancel()

	find := func() (cache, bool) {
		items := list() // a new list every time, so sizes are read again
		i := slices.IndexFunc(items, func(c cache) bool { return c.ID == id })
		if i < 0 {
			return cache{}, false
		}
		return items[i], true
	}
	c, ok := find()
	if !ok {
		return 0, fmt.Errorf("%q isn't there to clear", id)
	}
	before, err := c.size(ctx)
	if err != nil {
		return 0, err
	}
	if err := c.clear(ctx); err != nil {
		return 0, err
	}
	c, ok = find()
	if !ok {
		return before, nil
	}
	after, err := c.size(ctx)
	if err != nil && !errors.Is(err, errNotFound) {
		return 0, err
	}
	return max(0, before-after), nil
}

// dirSize adds up the files in dir without following links.
func dirSize(ctx context.Context, dir string) (int64, error) {
	if !filepath.IsAbs(dir) {
		return 0, errNotFound // for example GOCACHE=off
	}
	if _, err := os.Stat(dir); err != nil {
		return 0, errNotFound
	}
	var size atomic.Int64
	err := walk.Files(ctx, dir, func(_ string, info fs.FileInfo) { size.Add(info.Size()) })
	return size.Load(), err
}

// eachDump calls do for the .dmp files directly inside dir and returns their
// total size. It tries them all even if one fails.
func eachDump(dir string, do func(root *os.Root, name string) error) (int64, error) {
	root, err := os.OpenRoot(dir)
	if err != nil {
		return 0, errNotFound
	}
	defer root.Close()
	entries, err := os.ReadDir(dir)
	if err != nil {
		return 0, err
	}
	var size int64
	var errs []error
	for _, entry := range entries {
		if !entry.Type().IsRegular() || !strings.EqualFold(filepath.Ext(entry.Name()), ".dmp") {
			continue
		}
		info, err := entry.Info()
		if err != nil {
			continue
		}
		size += info.Size()
		errs = append(errs, do(root, entry.Name()))
	}
	return size, errors.Join(errs...)
}

// docker always talks to Docker Desktop on this computer. Without --context, a
// DOCKER_HOST setting could point these commands at somebody's server.
func docker(ctx context.Context, args ...string) (string, error) {
	if !dockerRunning() {
		return "", errNotFound
	}
	return run(ctx, "docker", append([]string{"--context", "desktop-linux"}, args...)...)
}

// dockerRunning tries Docker Desktop's connection. Starting the docker program
// just to be told it's off can take a minute.
func dockerRunning() bool {
	pipe, err := os.OpenFile(`\\.\pipe\dockerDesktopLinuxEngine`, os.O_RDWR, 0)
	if err != nil {
		return errors.Is(err, errPipeBusy) // busy with someone else, so it is running
	}
	pipe.Close()
	return true
}

func dockerRun(args ...string) func(context.Context) error {
	return func(ctx context.Context) error {
		_, err := docker(ctx, args...)
		return err
	}
}

var reportMu sync.Mutex

// dockerReport runs "docker system df". Docker refuses to make two reports at
// once, so they take turns.
func dockerReport(ctx context.Context, args ...string) (string, error) {
	reportMu.Lock()
	defer reportMu.Unlock()
	return docker(ctx, append([]string{"system", "df"}, args...)...)
}

// usage is what one kind of thing takes inside Docker.
type usage struct {
	total, unused int64 // bytes
	count, active int   // active ones are in use
}

func plural(n int, one, many string) string {
	if n == 1 {
		return "1 " + one
	}
	return fmt.Sprintf("%d %s", n, many)
}

func imagesDetail(u usage) string {
	images := plural(u.count, "image", "images")
	if u.count == 0 {
		return images
	}
	return fmt.Sprintf("%s, %d used by a container", images, u.active)
}

func containersDetail(u usage) string {
	containers := plural(u.count, "container", "containers")
	if u.count == 0 {
		return containers
	}
	return fmt.Sprintf("%s, %d running", containers, u.active)
}

func dockerUsage(ctx context.Context) (map[string]usage, error) {
	ctx, cancel := context.WithTimeout(ctx, measureLimit)
	defer cancel()
	out, err := dockerReport(ctx, "--format", "{{.Type}}\t{{.TotalCount}}\t{{.Active}}\t{{.Size}}\t{{.Reclaimable}}")
	if err != nil {
		return nil, err
	}
	return parseUsage(out)
}

// parseUsage reads lines such as "Images\t5\t2\t4.2GB\t1.2GB (28%)".
func parseUsage(out string) (map[string]usage, error) {
	kinds := make(map[string]usage)
	for line := range strings.Lines(out) {
		fields := strings.Split(strings.TrimSpace(line), "\t")
		if len(fields) != 5 {
			return nil, fmt.Errorf("can't read Docker's report: %q", line)
		}
		count, err := strconv.Atoi(fields[1])
		if err != nil {
			return nil, err
		}
		active, err := strconv.Atoi(fields[2])
		if err != nil {
			return nil, err
		}
		total, err := parseSize(fields[3])
		if err != nil {
			return nil, err
		}
		size, _, _ := strings.Cut(fields[4], " ")
		unused, err := parseSize(size)
		if err != nil {
			return nil, err
		}
		kinds[fields[0]] = usage{total, unused, count, active}
	}
	return kinds, nil
}

// Docker Desktop keeps container logs inside its own Linux system. The folder
// has moved between versions, so use the first one that exists.
const eachLog = `for d in /var/lib/docker/containers /mnt/docker-desktop-disk/data/docker/containers; do
  [ -d "$d" ] || continue
  for f in "$d"/*/*-json.log*; do [ -f "$f" ] && %s; done
  exit 0
done
exit 3`

func dockerLogs(ctx context.Context, do string) (string, error) {
	if !dockerRunning() {
		return "", errNotFound // wsl would start Docker's system by itself
	}
	return run(ctx, "wsl", "-d", "docker-desktop", "-u", "root", "-e", "sh", "-c", fmt.Sprintf(eachLog, do))
}

func dockerLogsSize(ctx context.Context) (int64, error) {
	out, err := dockerLogs(ctx, `stat -c %s "$f"`)
	if err != nil {
		return 0, err
	}
	var total int64
	for _, field := range strings.Fields(out) {
		size, err := strconv.ParseInt(field, 10, 64)
		if err != nil {
			return 0, err
		}
		total += size
	}
	return total, nil
}

// clearDockerLogs empties the files instead of deleting them, because running
// containers keep theirs open.
func clearDockerLogs(ctx context.Context) error {
	_, err := dockerLogs(ctx, `: > "$f"`)
	return err
}

func dockerDiskPath() string {
	return filepath.Join(os.Getenv("LOCALAPPDATA"), "Docker", "wsl", "disk", "docker_data.vhdx")
}

// dockerDisk is the file that holds everything in Docker. It can only be shrunk.
func dockerDisk() (Item, bool) {
	info, err := os.Stat(dockerDiskPath())
	if err != nil {
		return Item{}, false
	}
	return Item{ID: diskID, Name: "Docker's disk", Size: info.Size()}, true
}

// parseSize reads the sizes Docker prints, such as "1.25GB" or "512B".
func parseSize(s string) (int64, error) {
	units := []struct {
		name string
		size float64
	}{{"TB", 1e12}, {"GB", 1e9}, {"MB", 1e6}, {"kB", 1e3}, {"KB", 1e3}, {"B", 1}}
	for _, unit := range units {
		if number, ok := strings.CutSuffix(s, unit.name); ok {
			value, err := strconv.ParseFloat(number, 64)
			return int64(value * unit.size), err
		}
	}
	return 0, fmt.Errorf("can't read size %q", s)
}

const (
	createNoWindow = 0x08000000
	errPipeBusy    = syscall.Errno(231)
)

func run(ctx context.Context, name string, args ...string) (string, error) {
	path, err := exec.LookPath(name)
	if err != nil {
		return "", errNotFound
	}
	cmd := exec.CommandContext(ctx, path, args...)
	cmd.SysProcAttr = &syscall.SysProcAttr{HideWindow: true, CreationFlags: createNoWindow}
	cmd.WaitDelay = 5 * time.Second
	out, err := cmd.Output()
	if err != nil {
		var exit *exec.ExitError
		if errors.As(err, &exit) && len(exit.Stderr) > 0 {
			return "", fmt.Errorf("%s: %s", name, strings.TrimSpace(string(exit.Stderr)))
		}
		return "", fmt.Errorf("%s: %w", name, err)
	}
	return string(out), nil
}
