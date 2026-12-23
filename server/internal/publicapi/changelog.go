package publicapi

import (
	"cmp"
	"context"
	"encoding/json/jsontext"
	"encoding/json/v2"
	"io"
	"net/http"
	"os"
	"regexp"
	"slices"
	"strconv"
	"strings"
	"sync"
	"time"

	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
)

const (
	changelogTTL      = 30 * time.Minute
	changelogTimeout  = 5 * time.Second
	changelogMaxBytes = 10 << 20
	changelogURL      = "https://raw.githubusercontent.com/es94111/AssetPilot/%s/changelog.json"
)

// release 只解析版本，其他內容原樣送出。
type release struct {
	version string
	raw     jsontext.Value
}

func (r *release) UnmarshalJSON(b []byte) error {
	var v struct {
		Version jsontext.Value `json:"version"`
	}
	if err := json.Unmarshal(b, &v); err != nil {
		return err
	}
	r.version, r.raw = text(v.Version), slices.Clone(b)
	return nil
}

func (r release) MarshalJSON() ([]byte, error) { return r.raw, nil }

// text 對應 String(value)，只用在版本號。
func text(v jsontext.Value) string {
	var s string
	if json.Unmarshal(v, &s) == nil {
		return s
	}
	return string(v)
}

type releaseNotes struct {
	current  string
	releases []release
}

// changelog 合併映像內的 changelog.json 與 GitHub 上的版本。
type changelog struct {
	d    *core.Deps
	path string // 相對於執行目錄，映像內是 /app/changelog.json
	url  string

	mu       sync.Mutex
	cached   *releaseNotes // 只留最近一次的結果
	cachedAt time.Time
}

func newChangelog(d *core.Deps, path string) *changelog {
	return &changelog{d: d, path: path, url: changelogURL}
}

func (c *changelog) get(r *http.Request, _ auth.Identity) (*httpapi.Response, error) {
	query := r.URL.Query()
	body, local := c.local()
	if query.Get("local") != "1" {
		merged := local
		if remote := c.remote(r.Context(), query.Get("refresh") == "1"); remote != nil {
			merged = merge(local.releases, *remote)
			body = map[string]any{"currentVersion": merged.current, "releases": merged.releases}
		}
		installed := cmp.Or(local.current, "0.0")
		latest := cmp.Or(merged.current, installed)
		body["localCurrentVersion"] = installed
		body["latestVersion"] = latest
		body["updateAvailable"] = compareVersions(latest, installed) > 0
		body["availableReleases"] = slices.DeleteFunc(slices.Clone(merged.releases), func(r release) bool {
			return compareVersions(r.version, installed) <= 0
		})
	}
	resp, err := httpapi.JSON(http.StatusOK, body)
	if err != nil {
		return nil, err
	}
	resp.Header.Set("Cache-Control", "no-store, no-cache, must-revalidate, proxy-revalidate")
	resp.Header.Set("Pragma", "no-cache")
	resp.Header.Set("Expires", "0")
	return resp, nil
}

// local 每次都重新讀檔。讀不到或格式錯誤時當成沒有任何版本。
func (c *changelog) local() (map[string]any, releaseNotes) {
	b, err := os.ReadFile(c.path)
	if err == nil {
		if body, notes, ok := parseNotes(b); ok {
			return body, notes
		}
	}
	return map[string]any{"currentVersion": "0.0", "releases": []release{}}, releaseNotes{current: "0.0"}
}

func parseNotes(b []byte) (map[string]any, releaseNotes, bool) {
	var fields map[string]jsontext.Value
	if json.Unmarshal(b, &fields) != nil || fields == nil {
		return nil, releaseNotes{}, false
	}
	var notes releaseNotes
	if v, ok := fields["currentVersion"]; ok && string(v) != "null" {
		notes.current = text(v)
	}
	if v, ok := fields["releases"]; ok && json.Unmarshal(v, &notes.releases) != nil {
		return nil, releaseNotes{}, false
	}
	body := make(map[string]any, len(fields)+4)
	for k, v := range fields {
		body[k] = v
	}
	return body, notes, true
}

// remote 對應 fetchRemoteChangelog。兩個分支都讀不到時回傳 nil，下次再試。
func (c *changelog) remote(ctx context.Context, refresh bool) *releaseNotes {
	now := c.d.Now()
	c.mu.Lock()
	cached, fresh := c.cached, now.Sub(c.cachedAt) < changelogTTL
	c.mu.Unlock()
	if !refresh && cached != nil && fresh {
		return cached
	}
	branches := []string{"main", "dev"}
	found := make([]*releaseNotes, len(branches))
	var wg sync.WaitGroup
	for i, branch := range branches {
		wg.Go(func() { found[i] = c.fetch(ctx, branch) })
	}
	wg.Wait()
	var all []release
	latest, reached := "0.0", false
	for _, notes := range found {
		if notes == nil {
			continue
		}
		reached = true
		all = append(all, notes.releases...)
		if notes.current != "" && compareVersions(notes.current, latest) > 0 {
			latest = notes.current
		}
	}
	if !reached {
		return nil
	}
	result := &releaseNotes{latest, newestFirst(all)}
	c.mu.Lock()
	c.cached, c.cachedAt = result, now
	c.mu.Unlock()
	return result
}

func (c *changelog) fetch(ctx context.Context, branch string) *releaseNotes {
	ctx, cancel := context.WithTimeout(ctx, changelogTimeout)
	defer cancel()
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, strings.Replace(c.url, "%s", branch, 1), nil)
	if err != nil {
		return nil
	}
	res, err := c.d.HTTP.Do(req)
	if err != nil {
		return nil
	}
	defer func() { _ = res.Body.Close() }()
	b, err := io.ReadAll(io.LimitReader(res.Body, changelogMaxBytes))
	if err != nil || res.StatusCode < 200 || res.StatusCode > 299 {
		return nil
	}
	body, notes, ok := parseNotes(b)
	if _, listed := body["releases"]; !ok || !listed || notes.releases == nil {
		return nil
	}
	return &notes
}

// merge 對應 mergeChangelogs：同一版本以 GitHub 的內容為準。
func merge(local []release, remote releaseNotes) releaseNotes {
	releases := newestFirst(append(slices.Clone(local), remote.releases...))
	current := remote.current
	if len(releases) > 0 && compareVersions(releases[0].version, remote.current) > 0 {
		current = releases[0].version
	}
	return releaseNotes{current, releases}
}

// newestFirst 去掉重複的版本，後面的內容蓋過前面的，但保留第一次出現的位置。
func newestFirst(all []release) []release {
	out, index := make([]release, 0, len(all)), map[string]int{}
	for _, r := range all {
		if i, seen := index[r.version]; seen {
			out[i] = r
			continue
		}
		index[r.version] = len(out)
		out = append(out, r)
	}
	slices.SortStableFunc(out, func(a, b release) int { return compareVersions(b.version, a.version) })
	return out
}

var leadingInt = regexp.MustCompile(`^[+-]?\d+`)

// compareVersions 逐段比較數字，看不懂的部分當成 0，與 parseInt(n) || 0 相同。
func compareVersions(a, b string) int {
	left, right := strings.Split(a, "."), strings.Split(b, ".")
	part := func(parts []string, i int) float64 {
		if i >= len(parts) {
			return 0
		}
		n, _ := strconv.ParseFloat(leadingInt.FindString(strings.TrimSpace(parts[i])), 64)
		return n
	}
	for i := range max(len(left), len(right)) {
		if c := cmp.Compare(part(left, i), part(right, i)); c != 0 {
			return c
		}
	}
	return 0
}
