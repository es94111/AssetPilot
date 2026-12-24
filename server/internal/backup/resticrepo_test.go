package backup

import (
	"fmt"
	"maps"
	"os"
	"path/filepath"
	"slices"
	"strings"
	"testing"
	"time"

	"github.com/es94111/AssetPilot/server/internal/config"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// 照 14 天與至少 8 份的規則清理，沒有紀錄的快照一律保留。
func TestResticRetention(t *testing.T) {
	t.Parallel()
	r := newResticSite(t, testdb.New(t), nil)
	add := func(run string, days int, tag string) fakeSnapshot {
		return fakeSnapshot{ID: hexSum([]byte(run)), Time: fixedNow.Add(-time.Duration(days) * 24 * time.Hour), Paths: []string{"/x"}, Tags: []string{tag, runTag(run)}}
	}
	records := map[string]runRecord{"lost": {status: "failed"}, "other": {status: "success", snapshotID: "不是這一份"}}
	list := []fakeSnapshot{add("lost", 0, verifiedTag), add("unknown", 400, verifiedTag), add("other", 300, verifiedTag), add("stale", 20, pendingTag), add("fresh", 2, pendingTag)}
	for _, days := range []int{0, 2, 3, 20, 21, 22, 23, 24, 25, 26, 27, 28} {
		s := add(fmt.Sprintf("age-%d", days), days, verifiedTag)
		list = append(list, s)
		records[fmt.Sprintf("age-%d", days)] = runRecord{"success", s.ID}
	}
	if err := r.files.save(list); err != nil {
		t.Fatal(err)
	}
	settings := resticSettings{RetentionDays: 14, MinimumSnapshots: 8}
	if err := r.repo.retain(t.Context(), settings, func([]string) (map[string]runRecord, error) { return records, nil }); err != nil {
		t.Fatal(err)
	}
	if err := r.repo.prune(t.Context(), 14, fixedNow); err != nil {
		t.Fatal(err)
	}
	var left []string
	for _, s := range r.files.list() {
		for _, tag := range s.Tags {
			if run, ok := strings.CutPrefix(tag, runTagPrefix); ok {
				left = append(left, run)
			}
		}
	}
	slices.Sort(left)
	if want := []string{"age-0", "age-2", "age-20", "age-21", "age-22", "age-23", "age-24", "age-3", "fresh", "lost", "other", "unknown"}; !slices.Equal(left, want) {
		t.Errorf("剩下 %v，應為 %v", left, want)
	}
	if r.count(pendingTag+","+runTag("lost")) != 1 {
		t.Error("記錄為失敗的快照應改回待確認")
	}
}

func TestResticRepositorySettings(t *testing.T) {
	t.Parallel()
	base := map[string]string{
		"ASSETPILOT_RESTIC_ENDPOINT": "https://s3.eu-amsterdam-1.megas4.com/", "ASSETPILOT_RESTIC_BUCKET": " assetpilot-restic ", "ASSETPILOT_RESTIC_REGION": "us-east-2",
		"ASSETPILOT_RESTIC_PASSWORD": "p", "ASSETPILOT_RESTIC_ACCESS_KEY_ID": "a", "ASSETPILOT_RESTIC_SECRET_ACCESS_KEY": "s",
	}
	if repo := resticRepository(config.FromMap(base)); repo == nil || repo.url != "s3:https://s3.eu-amsterdam-1.megas4.com/assetpilot-restic/assetpilot" {
		t.Error(repo)
	}
	for name, value := range map[string]string{
		"TRANSACTION_PHOTO_S3_BUCKET": "assetpilot-restic", "MEGA_S4_BUCKET": "assetpilot-restic", "S3_BUCKET": "assetpilot-restic",
		"ASSETPILOT_RESTIC_ENDPOINT": "https://s3.eu-amsterdam-1.megas4.com.other.example", "ASSETPILOT_RESTIC_BUCKET": "A", "ASSETPILOT_RESTIC_REGION": "", "ASSETPILOT_RESTIC_PASSWORD": "  ",
	} {
		changed := maps.Clone(base)
		changed[name] = value
		if repo := resticRepository(config.FromMap(changed)); repo != nil {
			t.Errorf("%s=%q 應視為沒有設定", name, value)
		}
	}
}

// 檢查憑證卻沒有指定信任哪一份時，要替 pg_dump 準備系統憑證加上自訂的憑證。
func TestSystemCAs(t *testing.T) {
	t.Parallel()
	for want, list := range map[bool][][]string{
		true:  {{"PGSSLMODE=verify-full"}},
		false: {{"PGSSLMODE=disable"}, {"PGSSLMODE=require"}, {"PGSSLMODE=verify-full", "PGSSLROOTCERT=/x"}},
	} {
		for _, variables := range list {
			if got := needsSystemCAs(variables); got != want {
				t.Errorf("%v：得到 %t", variables, got)
			}
		}
	}
	dir := t.TempDir()
	file := func(name, content string) string {
		if err := os.WriteFile(filepath.Join(dir, name), []byte(content), 0o600); err != nil {
			t.Fatal(err)
		}
		return filepath.Join(dir, name)
	}
	env := map[string]string{"SSL_CERT_FILE": file("system", "SYSTEM"), "NODE_EXTRA_CA_CERTS": file("extra", "EXTRA")}
	target := filepath.Join(dir, "roots")
	if err := writeSystemCAs(config.FromMap(env), target); err != nil {
		t.Fatal(err)
	}
	if b, err := os.ReadFile(target); err != nil || string(b) != "SYSTEM\nEXTRA" {
		t.Errorf("%q %v", b, err)
	}
	if err := writeSystemCAs(config.FromMap(map[string]string{"SSL_CERT_FILE": filepath.Join(dir, "missing")}), target); err == nil {
		t.Error("找不到系統憑證時不能產生空的檔案")
	}
}
