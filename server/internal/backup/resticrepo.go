package backup

import (
	"bytes"
	"cmp"
	"context"
	"encoding/json/jsontext"
	"encoding/json/v2"
	"errors"
	"os"
	"path"
	"path/filepath"
	"regexp"
	"slices"
	"strings"
	"time"

	"github.com/es94111/AssetPilot/server/internal/config"
	"github.com/es94111/AssetPilot/server/internal/jsin"
	"github.com/es94111/AssetPilot/server/internal/objectstore"
)

// 呼叫 restic 執行檔，對應 lib/resticBackupRepository.ts。

// resticError 對應 ResticBackupError。代碼會存進資料庫並顯示給管理員，不能放入路徑或憑證。
type resticError string

func (e resticError) Error() string { return "restic: " + string(e) }

const (
	resticHost   = "assetpilot"
	pendingTag   = "assetpilot-pending"
	verifiedTag  = "assetpilot-verified"
	runTagPrefix = "assetpilot-run-"

	badSnapshot = resticError("snapshot_verification_failed")
)

var (
	bucketName  = regexp.MustCompile(`^[a-z0-9][a-z0-9.-]{1,61}[a-z0-9]$`)
	regionName  = regexp.MustCompile(`^[a-z0-9-]+$`)
	snapshotID  = regexp.MustCompile(`^[a-f0-9]{64}$`)
	shortID     = regexp.MustCompile(`^[a-f0-9]{8,64}$`)
	resticLimit = 120 * time.Minute
)

type resticRepo struct {
	url, password, accessKey, secretKey, region string
	env                                         config.Env
}

// resticRepository 對應 getResticRepository。只接受專用的 MEGA S4 桶，設定不完整時回傳 nil。
func resticRepository(env config.Env) *resticRepo {
	get := func(name string) string { return env.Get("ASSETPILOT_RESTIC_" + name) }
	endpoint, bucket, region := jsin.Trim(get("ENDPOINT")), jsin.Trim(get("BUCKET")), jsin.Trim(get("REGION"))
	repo := &resticRepo{password: get("PASSWORD"), accessKey: get("ACCESS_KEY_ID"), secretKey: get("SECRET_ACCESS_KEY"), region: region, env: env}
	for _, secret := range []string{repo.password, repo.accessKey, repo.secretKey} {
		if jsin.Trim(secret) == "" {
			return nil
		}
	}
	if !objectstore.IsMegaEndpoint(endpoint) || !bucketName.MatchString(bucket) || !regionName.MatchString(region) {
		return nil
	}
	for _, name := range []string{"MEGA_S4_BUCKET", "TRANSACTION_PHOTO_S3_BUCKET", "S3_BUCKET"} {
		if jsin.Trim(env.Get(name)) == bucket {
			return nil
		}
	}
	repo.url = "s3:" + strings.TrimSuffix(endpoint, "/") + "/" + bucket + "/assetpilot"
	return repo
}

type resticSnapshot struct {
	ID    string    `json:"id"`
	Time  time.Time `json:"time"`
	Paths []string  `json:"paths"`
	Tags  []string  `json:"tags"`
}

func runTag(id string) string { return runTagPrefix + id }

// execute 執行一次 restic。憑證只放在子程序的環境變數，也不記錄它的錯誤輸出。
func (repo *resticRepo) execute(ctx context.Context, waitForLock bool, args ...string) ([]byte, error) {
	options := []string{"-o", "s3.bucket-lookup=path", "-o", "s3.connections=2"}
	if waitForLock {
		// 其他主機留下的鎖超過 30 分鐘才算過期。
		options = append([]string{"--retry-lock", "35m"}, options...)
	}
	out, err := runTool(ctx, tool{
		name: "restic", args: append(options, args...), limit: resticLimit, path: repo.env.Get("PATH"),
		env: []string{
			"PATH=" + repo.env.Get("PATH"), "HOME=" + repo.env.Get("HOME"), "SSL_CERT_FILE=" + repo.env.Get("SSL_CERT_FILE"),
			"RESTIC_CACHE_DIR=" + filepath.Join(cmp.Or(repo.env.Get("TMPDIR"), "/tmp"), "assetpilot-restic-cache"),
			"RESTIC_REPOSITORY=" + repo.url, "RESTIC_PASSWORD=" + repo.password,
			"AWS_ACCESS_KEY_ID=" + repo.accessKey, "AWS_SECRET_ACCESS_KEY=" + repo.secretKey, "AWS_DEFAULT_REGION=" + repo.region,
		},
	})
	if err == nil {
		return out, nil
	}
	if ctx.Err() != nil {
		return nil, resticError("backup_interrupted")
	}
	if errors.Is(err, errToolMissing) {
		return nil, resticError("restic_unavailable")
	}
	switch exitCode(err) {
	case 3:
		return nil, resticError("snapshot_incomplete")
	case 10:
		return nil, resticError("repository_not_initialized")
	case 11:
		return nil, errLocked
	case 12:
		return nil, resticError("repository_credentials_invalid")
	}
	return nil, resticError("repository_unavailable")
}

const errLocked = resticError("repository_locked")

func (repo *resticRepo) run(ctx context.Context, args ...string) ([]byte, error) {
	out, err := repo.execute(ctx, true, args...)
	if !errors.Is(err, errLocked) {
		return out, err
	}
	// 重試只會等待，過期的鎖要用 unlock 清掉。使用中的鎖不受影響。
	if _, err := repo.execute(ctx, false, "unlock"); err != nil {
		return nil, err
	}
	return repo.execute(ctx, false, args...)
}

func (repo *resticRepo) snapshots(ctx context.Context, tag string) ([]resticSnapshot, error) {
	out, err := repo.run(ctx, "snapshots", "--json", "--host", resticHost, "--tag", tag)
	if err != nil {
		return nil, err
	}
	var list []resticSnapshot
	if err := json.Unmarshal(out, &list); err != nil {
		if jsontext.Value(out).IsValid() {
			return nil, badSnapshot
		}
		return nil, errors.New("restic 的輸出不是 JSON")
	}
	for _, s := range list {
		if !snapshotID.MatchString(s.ID) || s.Paths == nil || s.Time.IsZero() {
			return nil, badSnapshot
		}
	}
	return list, nil
}

// batches 每次處理一百份，命令列才不會太長。
func (repo *resticRepo) batches(ctx context.Context, list []resticSnapshot, args ...string) error {
	for batch := range slices.Chunk(list, 100) {
		full := slices.Clone(args)
		for _, s := range batch {
			full = append(full, s.ID)
		}
		if _, err := repo.run(ctx, full...); err != nil {
			return err
		}
	}
	return nil
}

func (s resticSnapshot) manifest() (string, error) {
	if len(s.Paths) != 1 || !strings.HasPrefix(s.Paths[0], "/") || path.Clean(s.Paths[0]) != s.Paths[0] {
		return "", badSnapshot
	}
	return path.Join(s.Paths[0], "manifest.json"), nil
}

type savedSnapshot struct {
	id        string
	knownGaps int64
}

// recover 對應 recoverResticSnapshot：找出這次執行已經驗證過的快照，沒有就回傳 nil。
func (repo *resticRepo) recover(ctx context.Context, runID string) (*savedSnapshot, error) {
	list, err := repo.snapshots(ctx, verifiedTag+","+runTag(runID))
	if err != nil || len(list) == 0 {
		return nil, err
	}
	if len(list) != 1 {
		return nil, badSnapshot
	}
	file, err := list[0].manifest()
	if err != nil {
		return nil, err
	}
	// --json 讓等待鎖的提示不會混進輸出。
	out, err := repo.run(ctx, "dump", "--json", list[0].ID, file)
	if err != nil {
		return nil, err
	}
	var m struct {
		RunID     string `json:"runId"`
		KnownGaps *int64 `json:"knownGaps"`
	}
	if err := json.Unmarshal(out, &m); err != nil || m.RunID != runID || m.KnownGaps == nil || *m.KnownGaps < 0 {
		return nil, badSnapshot
	}
	return &savedSnapshot{list[0].ID, *m.KnownGaps}, nil
}

// discardInterrupted 對應 discardInterruptedResticSnapshots。上傳到一半的快照可能不完整，不能沿用。
func (repo *resticRepo) discardInterrupted(ctx context.Context, runID string) error {
	list, err := repo.snapshots(ctx, pendingTag+","+runTag(runID))
	if err != nil {
		return err
	}
	return repo.batches(ctx, list, "forget")
}

// upload 對應 uploadResticSnapshot：上傳後整份讀回核對，通過才標為已驗證。
func (repo *resticRepo) upload(ctx context.Context, runID, dir string, manifest []byte) (*savedSnapshot, error) {
	out, err := repo.run(ctx, "backup", "--json", "--quiet", "--host", resticHost, "--tag", pendingTag, "--tag", runTag(runID), dir)
	if err != nil {
		return nil, err
	}
	var id string
	for line := range bytes.Lines(out) {
		var entry struct {
			Type string `json:"message_type"`
			ID   string `json:"snapshot_id"`
		}
		if err := json.Unmarshal(line, &entry); err == nil && entry.Type == "summary" {
			id = entry.ID
			break
		}
	}
	if !shortID.MatchString(id) {
		return nil, badSnapshot
	}
	list, err := repo.snapshots(ctx, pendingTag+","+runTag(runID))
	if err != nil {
		return nil, err
	}
	list = slices.DeleteFunc(list, func(s resticSnapshot) bool { return !strings.HasPrefix(s.ID, id) })
	if len(list) != 1 {
		return nil, badSnapshot
	}
	if err := repo.verify(ctx, list[0], dir, manifest); err != nil {
		return nil, err
	}
	if _, err := repo.run(ctx, "tag", "--remove", pendingTag, "--add", verifiedTag, list[0].ID); err != nil {
		return nil, err
	}
	saved, err := repo.recover(ctx, runID)
	if err == nil && saved == nil {
		err = badSnapshot
	}
	return saved, err
}

func (repo *resticRepo) verify(ctx context.Context, s resticSnapshot, dir string, manifest []byte) error {
	file, err := s.manifest()
	if err != nil {
		return err
	}
	target, err := os.MkdirTemp(dir, ".restic-verify-")
	if err != nil {
		return err
	}
	defer func() { _ = os.RemoveAll(target) }()
	if _, err := repo.run(ctx, "--no-cache", "restore", s.ID, "--target", target, "--verify", "--quiet"); err != nil {
		return err
	}
	restored, err := os.ReadFile(filepath.Join(target, filepath.FromSlash(file)))
	if err != nil {
		return err
	}
	if !bytes.Equal(restored, manifest) {
		return badSnapshot
	}
	return nil
}

type runRecord struct {
	status     string
	snapshotID string
}

// retain 對應 applyResticRetention：只清理資料庫有成功紀錄的快照。
func (repo *resticRepo) retain(ctx context.Context, settings resticSettings, find func(runIDs []string) (map[string]runRecord, error)) error {
	list, err := repo.snapshots(ctx, verifiedTag)
	if err != nil {
		return err
	}
	runOf := func(s resticSnapshot) string {
		for _, tag := range s.Tags {
			if id, ok := strings.CutPrefix(tag, runTagPrefix); ok {
				return id
			}
		}
		return ""
	}
	ids := []string{}
	for _, s := range list {
		if id := runOf(s); id != "" {
			ids = append(ids, id)
		}
	}
	records, err := find(ids)
	if err != nil {
		return err
	}
	var failed, succeeded []resticSnapshot
	for _, s := range list {
		// 還原較舊的資料庫會失去執行紀錄，沒有紀錄的快照一律保留。
		switch record := records[runOf(s)]; {
		case record.status == "failed":
			failed = append(failed, s)
		case record.status == "success" && record.snapshotID == s.ID:
			succeeded = append(succeeded, s)
		}
	}
	// 標籤可能已經寫入，只是回應或最後的核對遺失了。
	if err := repo.batches(ctx, failed, "tag", "--remove", verifiedTag, "--add", pendingTag); err != nil {
		return err
	}
	if int64(len(succeeded)) <= settings.MinimumSnapshots {
		return nil
	}
	slices.SortFunc(succeeded, func(a, b resticSnapshot) int {
		return cmp.Or(cmp.Compare(b.Time.UnixMilli(), a.Time.UnixMilli()), strings.Compare(a.ID, b.ID))
	})
	cutoff := succeeded[0].Time.Add(-time.Duration(settings.RetentionDays) * 24 * time.Hour)
	expired := slices.DeleteFunc(succeeded[settings.MinimumSnapshots:], func(s resticSnapshot) bool {
		return s.Time.UnixMilli() >= cutoff.UnixMilli()
	})
	return repo.batches(ctx, expired, "forget")
}

// prune 對應 pruneResticRepository。
func (repo *resticRepo) prune(ctx context.Context, retentionDays int64, now time.Time) error {
	if _, err := repo.run(ctx, "check"); err != nil {
		return err
	}
	list, err := repo.snapshots(ctx, pendingTag)
	if err != nil {
		return err
	}
	cutoff := now.Add(-time.Duration(retentionDays) * 24 * time.Hour)
	list = slices.DeleteFunc(list, func(s resticSnapshot) bool { return !s.Time.Before(cutoff) })
	if err := repo.batches(ctx, list, "forget"); err != nil {
		return err
	}
	if _, err := repo.run(ctx, "prune"); err != nil {
		return err
	}
	_, err = repo.run(ctx, "check")
	return err
}
