package caches

import (
	"context"
	"encoding/json"
	"fmt"
	"strings"
)

const volumePrefix = "docker-volume:"

// volume is one Docker volume, as "docker system df -v" describes it.
type volume struct {
	Name   string
	Labels string
	Links  string // how many containers use it
	Size   string
}

func (v volume) unnamed() bool { return strings.Contains(v.Labels, "com.docker.volume.anonymous") }

// volumeCaches lists the volumes no container uses. Each named one is separate,
// because it can hold a database somebody still wants.
func volumeCaches(ctx context.Context) ([]cache, error) {
	ctx, cancel := context.WithTimeout(ctx, measureLimit)
	defer cancel()
	out, err := dockerReport(ctx, "--verbose", "--format", "{{json .Volumes}}")
	if err != nil {
		return nil, err
	}
	return parseVolumes(out)
}

func parseVolumes(out string) ([]cache, error) {
	var volumes []volume
	if err := json.Unmarshal([]byte(out), &volumes); err != nil {
		return nil, fmt.Errorf("can't read Docker's volumes: %w", err)
	}

	var list []cache
	var unnamed []string
	var unnamedSize int64
	for _, v := range volumes {
		if v.Links != "0" {
			continue
		}
		size, err := parseSize(v.Size)
		if err != nil {
			continue // Docker doesn't know its size
		}
		if v.unnamed() {
			unnamed = append(unnamed, v.Name)
			unnamedSize += size
			continue
		}
		list = append(list, volumeCache(Item{
			ID:      volumePrefix + v.Name,
			Name:    v.Name,
			Detail:  "Docker volume that no container uses now",
			Warning: "Any database in it is lost.",
		}, size, v.Name))
	}
	if len(unnamed) > 0 {
		list = append(list, volumeCache(Item{
			ID:      volumePrefix, // a real name is never empty
			Name:    "Docker unnamed volumes",
			Detail:  fmt.Sprintf("%d that no container uses now", len(unnamed)),
			Warning: "Any databases in them are lost.",
		}, unnamedSize, unnamed...))
	}
	return list, nil
}

func volumeCache(item Item, size int64, names ...string) cache {
	return cache{
		Item: item,
		size: func(context.Context) (int64, error) { return size, nil },
		// Docker refuses to remove a volume that a container uses.
		clear: dockerRun(append([]string{"volume", "rm"}, names...)...),
	}
}
