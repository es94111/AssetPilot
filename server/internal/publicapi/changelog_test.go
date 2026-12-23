package publicapi

import (
	"encoding/json"
	"io"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"strings"
	"sync"
	"sync/atomic"
	"testing"
	"time"

	"github.com/es94111/AssetPilot/server/internal/auth"
)

type githubStub struct {
	sync.Mutex
	files map[string]string // 分支 → 內容，沒有就回 404
	hits  atomic.Int64
}

func TestChangelog(t *testing.T) {
	github := &githubStub{files: map[string]string{}}
	server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		github.hits.Add(1)
		github.Lock()
		defer github.Unlock()
		body, ok := github.files[strings.Trim(r.URL.Path, "/")]
		if !ok {
			w.WriteHeader(404)
		}
		_, _ = io.WriteString(w, body)
	}))
	defer server.Close()
	now := time.Unix(1_800_000_000, 0)
	d := deps(nil, nil)
	d.HTTP, d.Now = server.Client(), func() time.Time { return now }
	path := filepath.Join(t.TempDir(), "changelog.json")
	c := newChangelog(d, path)
	if !strings.HasPrefix(c.url, "https://raw.githubusercontent.com/es94111/AssetPilot/") {
		t.Fatal(c.url)
	}
	c.url = server.URL + "/%s"
	get := func(query string) string {
		t.Helper()
		resp, err := c.get(httptest.NewRequest("GET", "/api/changelog"+query, nil), auth.Identity{})
		if err != nil {
			t.Fatal(err)
		}
		if resp.Header.Get("Pragma") != "no-cache" || resp.Header.Get("Expires") != "0" {
			t.Errorf("%v", resp.Header)
		}
		return sorted(t, resp.Body)
	}
	expect := func(name, got, want string) {
		t.Helper()
		if want = sorted(t, []byte(want)); got != want {
			t.Errorf("%s\n得到 %s\n應為 %s", name, got, want)
		}
	}
	const empty = `{"currentVersion":"0.0","releases":[],"localCurrentVersion":"0.0","latestVersion":"0.0","updateAvailable":false,"availableReleases":[]}`
	expect("沒有檔案", get("?local=1"), `{"currentVersion":"0.0","releases":[]}`)
	expect("沒有檔案也連不上", get(""), empty)

	const local = `{"currentVersion": "6.9.0", "extra": 1.50, "releases": [{"version":"6.9.0","n":"本機"},{"version":"6.8.0"}]}`
	if err := os.WriteFile(path, []byte(local), 0o600); err != nil {
		t.Fatal(err)
	}
	before := github.hits.Load()
	expect("只看本機", get("?local=1"), local)
	if github.hits.Load() != before {
		t.Error("只看本機時不應連線")
	}
	expect("連不上 GitHub", get(""), `{"currentVersion":"6.9.0","extra":1.5,"releases":[{"version":"6.9.0","n":"本機"},{"version":"6.8.0"}],
		"localCurrentVersion":"6.9.0","latestVersion":"6.9.0","updateAvailable":false,"availableReleases":[]}`)

	github.Lock()
	github.files["main"] = `{"currentVersion":"6.10.0","releases":[{"version":"6.10.0"},{"version":"6.9.0","n":"遠端"}]}`
	github.files["dev"] = `{"currentVersion":"7.0.0-rc.1","releases":[{"version":"7.0.0-rc.1"},{"version":"6.10.0","n":"dev"}]}`
	github.Unlock()
	const merged = `{"currentVersion":"7.0.0-rc.1","releases":[{"version":"7.0.0-rc.1"},{"version":"6.10.0","n":"dev"},{"version":"6.9.0","n":"遠端"},{"version":"6.8.0"}],
		"localCurrentVersion":"6.9.0","latestVersion":"7.0.0-rc.1","updateAvailable":true,"availableReleases":[{"version":"7.0.0-rc.1"},{"version":"6.10.0","n":"dev"}]}`
	expect("合併兩個分支", get(""), merged)

	before = github.hits.Load()
	github.Lock()
	github.files = map[string]string{"main": `{"releases":"壞掉"}`, "dev": `not json`}
	github.Unlock()
	now = now.Add(changelogTTL - time.Second)
	expect("半小時內用暫存", get(""), merged)
	if github.hits.Load() != before {
		t.Error("暫存有效時不應連線")
	}
	if got := get("?refresh=1"); !strings.Contains(got, `"updateAvailable":false`) || github.hits.Load() != before+2 {
		t.Errorf("強制重新整理但內容無效時只剩本機資料：%s", got)
	}
	expect("失敗不會清掉暫存", get(""), merged)
	now = now.Add(2 * time.Second)
	if got := get("?refresh=true"); !strings.Contains(got, `"updateAvailable":false`) || github.hits.Load() != before+4 {
		t.Errorf("暫存過期要重新連線：%s", got)
	}

	together := sync.WaitGroup{}
	for range 20 {
		together.Go(func() { get("?refresh=1") })
	}
	together.Wait()
}

func sorted(t *testing.T, b []byte) string {
	t.Helper()
	var v any
	if err := json.Unmarshal(b, &v); err != nil {
		t.Fatalf("%v：%s", err, b)
	}
	out, _ := json.Marshal(v)
	return string(out)
}

func TestShippedChangelogIsReadable(t *testing.T) {
	b, err := os.ReadFile(filepath.Join("..", "..", "..", "changelog.json"))
	if err != nil {
		t.Fatal(err)
	}
	if _, notes, ok := parseNotes(b); !ok || notes.current == "" || len(notes.releases) == 0 || notes.releases[0].version != notes.current {
		t.Errorf("目前版本 %q，共 %d 個版本", notes.current, len(notes.releases))
	}
}

func TestCompareVersions(t *testing.T) {
	for _, c := range []struct {
		a, b string
		want int
	}{{"6.10.0", "6.9.0", 1}, {"6.9", "6.9.0", 0}, {"6.9.0.1", "6.9.0", 1}, {"7.0.0-rc.1", "7.0.0", 1}, {"7.0.0-rc", "7.0.0", 0}, {"x", "0.0", 0}, {"", "0", 0}, {"v7", "1", -1}} {
		if got := compareVersions(c.a, c.b); got != c.want {
			t.Errorf("%s 與 %s 得到 %d", c.a, c.b, got)
		}
	}
}
