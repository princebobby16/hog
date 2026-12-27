package caches

import "testing"

func TestParseVolumes(t *testing.T) {
	list, err := parseVolumes(`[
		{"Name":"aaa","Labels":"com.docker.volume.anonymous=","Links":"0","Size":"300MB"},
		{"Name":"bbb","Labels":"com.docker.volume.anonymous=","Links":"0","Size":"15MB"},
		{"Name":"ccc","Labels":"com.docker.volume.anonymous=","Links":"1","Size":"9GB"},
		{"Name":"shop_db","Labels":"com.docker.compose.project=shop","Links":"0","Size":"1.5GB"},
		{"Name":"live_db","Labels":"","Links":"2","Size":"2GB"}
	]`)
	if err != nil {
		t.Fatal(err)
	}
	want := map[string]int64{"docker-volume:shop_db": 1_500_000_000, "docker-volume:": 315_000_000}
	if len(list) != len(want) {
		t.Fatalf("got %d items, want %d", len(list), len(want))
	}
	for _, c := range list {
		size, _ := c.size(t.Context())
		if size != want[c.ID] || c.Warning == "" {
			t.Errorf("%q: got %d, warning %q", c.ID, size, c.Warning)
		}
	}
	if _, err := parseVolumes("nonsense"); err == nil {
		t.Error("read volumes from nonsense")
	}
}
