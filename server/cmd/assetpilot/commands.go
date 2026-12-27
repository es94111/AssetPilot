package main

import (
	"cmp"
	"context"
	"errors"
	"fmt"
	"io"
	"log/slog"
	"maps"
	"net/http"
	"os"
	"os/signal"
	"path/filepath"
	"slices"
	"strings"
	"syscall"
	"time"

	"github.com/es94111/AssetPilot/server/internal/app"
	"github.com/es94111/AssetPilot/server/internal/backup"
	"github.com/es94111/AssetPilot/server/internal/config"
	"github.com/es94111/AssetPilot/server/internal/keyring"
	"github.com/es94111/AssetPilot/server/internal/keyrotation"
	"github.com/es94111/AssetPilot/server/internal/obs"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/usertime"
)

// command 是一次性的維護工作，取代 tools/ 裡同名的 npm run 指令，參數相同。例如：
//
//	docker compose exec assetpilot assetpilot rotate:key --purpose=api-token
//
// 結果印到標準輸出，錯誤與紀錄印到標準錯誤。兩邊都不會出現金鑰的內容。
type command struct {
	usage string
	// prepare 只檢查參數，回傳要做的事。參數寫錯時還沒有讀設定，也沒有連上資料庫。
	prepare func(args []string) (action, error)
	// bare 給不需要設定檔、金鑰與資料庫的指令，有設定時不使用 prepare。
	bare func(ctx context.Context, env config.Env, args []string) error
}

type action func(context.Context, *terminal) error

var commands = map[string]command{
	"rotate:key":              {usage: rotateKeyUsage, prepare: rotateKey},
	"migrate:export":          {usage: migrateExportUsage, prepare: migrateExport},
	"migrate:import":          {usage: migrateImportUsage, prepare: migrateImport},
	"rootkek:openbao":         {usage: rootKEKUsage, prepare: rootKEK},
	"rotate-photo-master-key": {usage: masterKeyUsage, prepare: rotateMasterKey},
	"healthcheck":             {usage: healthcheckUsage, bare: healthcheck},
	"backup:seal":             {usage: sealUsage, bare: seal},
}

// terminal 是指令執行時用到的東西。
type terminal struct {
	env config.Env
	log *slog.Logger
	out io.Writer
}

func (t *terminal) say(format string, args ...any) { _, _ = fmt.Fprintf(t.out, format+"\n", args...) }

// usageError 是參數或設定寫錯，除了原因也印出用法。
type usageError string

func (e usageError) Error() string { return string(e) }

func wrong(format string, args ...any) error { return usageError(fmt.Sprintf(format, args...)) }

// plainError 的內容可以直接給操作的人看。其他錯誤只寫進紀錄，由紀錄遮住機密。
type plainError struct{ error }

func (e plainError) Unwrap() error { return e.error }

// runCommand 執行一個指令，回傳結束代碼。
func runCommand(ctx context.Context, args []string, stdout, stderr io.Writer) int {
	ctx, stop := signal.NotifyContext(ctx, os.Interrupt, syscall.SIGTERM)
	defer stop()
	cmd, known := commands[args[0]]
	if !known {
		_, _ = fmt.Fprintf(stderr, "沒有 %s 這個指令。可以使用：%s\n", args[0], strings.Join(slices.Sorted(maps.Keys(commands)), "、"))
		return 2
	}
	if cmd.bare != nil {
		if err := cmd.bare(ctx, config.FromOS(), args[1:]); err != nil {
			_, _ = fmt.Fprintln(stderr, err)
			return 1
		}
		return 0
	}
	// 沒有指定時只印警告，啟動過程的紀錄才不會蓋過結果。
	quiet := func(env config.Env) config.Env {
		return env.With(map[string]string{"LOG_LEVEL": cmp.Or(env.Get("LOG_LEVEL"), "warn")})
	}
	base := config.FromOS()
	t := &terminal{out: stdout, log: obs.NewLogger(quiet(base), stderr)}
	limitMemory(t.log, "/") // 和網站在同一個容器裡執行
	run, err := cmd.prepare(args[1:])
	if err == nil {
		t.env, err = config.LoadWith(t.log, config.Options{GenerateSecrets: !config.NodeBehind(base)})
	}
	if err == nil {
		t.env = quiet(t.env)
		t.log = obs.NewLogger(t.env, stderr)
		err = run(ctx, t)
	}
	if err == nil {
		return 0
	}
	_, _ = fmt.Fprintln(stderr, explain(t.log, cmd.usage, err))
	return 1
}

func explain(log *slog.Logger, usage string, err error) string {
	var misuse usageError
	var plain plainError
	var rotation *keyrotation.Error
	var provider keyring.RootKEKProviderError
	var setting keyring.ConfigurationError
	switch {
	case errors.As(err, &misuse):
		return misuse.Error() + "\n\n" + usage
	case errors.As(err, &rotation):
		return rotation.Code + ": " + rotation.Message
	case errors.As(err, &provider):
		return "RootKekProviderError: " + provider.Error()
	case errors.As(err, &setting):
		return "金鑰環設定錯誤：" + setting.Error()
	case errors.As(err, &plain):
		return plain.Error()
	case errors.Is(err, context.Canceled):
		return "已中斷。"
	case store.IsUnavailable(err), errors.Is(err, context.DeadlineExceeded):
		return "無法連線到資料庫，請確認 DATABASE_URL 與網路。"
	}
	log.Error("指令執行失敗", "err", err)
	return "操作失敗；未輸出任何金鑰資料。原因寫在上面的紀錄。"
}

// checkTimeout 是等資料庫與啟動檢查的期限。伺服器會一直重試，指令不行。
const checkTimeout = 30 * time.Second

// open 連上資料庫並通過啟動檢查，但不啟動網站與自動工作。用完要呼叫 done。
func (t *terminal) open(ctx context.Context) (a *app.App, done func(), err error) {
	if t.env.Get("DATABASE_URL") == "" {
		return nil, nil, wrong("請先設定 DATABASE_URL")
	}
	env := t.env
	if !config.NodeBehind(env) {
		env = alone(env)
	}
	a, err = app.New(ctx, app.Options{Env: env, Log: t.log, Now: time.Now, HTTP: newClient(env, t.log), Legacy: http.NotFoundHandler()})
	if err != nil {
		return nil, nil, err
	}
	done = func() {
		ctx, cancel := context.WithTimeout(context.WithoutCancel(ctx), abortTimeout)
		defer cancel()
		_ = a.Close(ctx)
	}
	limited, cancel := context.WithTimeout(ctx, checkTimeout)
	defer cancel()
	if err := a.Check(limited); err != nil {
		done()
		return nil, nil, err
	}
	return a, done, nil
}

// parse 讀取 --名稱=值、--名稱 值 與沒有值的 --名稱。寫錯或重複的一律拒絕，不會默默忽略。
// needsValue 說明每個選項要不要帶值，不在裡面的就是不認得。
func parse(args []string, needsValue map[string]bool) (map[string]string, error) {
	out := map[string]string{}
	for i := 0; i < len(args); i++ {
		name, value, inline := strings.Cut(args[i], "=")
		takes, known := needsValue[name]
		_, repeated := out[name]
		switch {
		case !known:
			return nil, wrong("未知選項：%s", args[i])
		case repeated:
			return nil, wrong("選項 %s 不可重複", name)
		case !takes && inline:
			return nil, wrong("選項 %s 不接受值", name)
		case takes && !inline && i+1 < len(args):
			i++
			value = args[i]
		}
		if takes && (value == "" || strings.HasPrefix(value, "--")) {
			return nil, wrong("選項 %s 缺少值", name)
		}
		out[name] = value
	}
	return out, nil
}

const rotateKeyUsage = `用法：
  assetpilot rotate:key --purpose=<jwt|api-token|photo> [--dry-run]
  assetpilot rotate:key --prepare --purpose=<用途> --confirm-backup
  assetpilot rotate:key --apply --purpose=<用途> --confirm-backup --confirm-all-instances-ready
  assetpilot rotate:key --activate --rotation=<id> --confirm-backup --confirm-all-instances-ready
  assetpilot rotate:key --resume --rotation=<id> --confirm-backup
  assetpilot rotate:key --rollback --rotation=<id> --confirm-backup

預設只做 dry-run。--apply 是 prepare、activate、批次重加密的便利寫法。
舊金鑰不會由此工具退役或銷毀。`

const (
	backupConfirmed = "--confirm-backup"
	allReady        = "--confirm-all-instances-ready"
)

// rotationRequest 是檢查過的 rotate:key 參數。
type rotationRequest struct {
	action   string
	purpose  keyring.Purpose
	rotation string
}

// parseRotation 對應 parseOptions，檢查的順序與文字和 Node 相同。
func parseRotation(args []string) (rotationRequest, error) {
	given, err := parse(args, map[string]bool{
		"--dry-run": false, "--prepare": false, "--apply": false, "--activate": false, "--resume": false, "--rollback": false,
		backupConfirmed: false, allReady: false, "--purpose": true, "--rotation": true,
	})
	if err != nil {
		return rotationRequest{}, err
	}
	has := func(name string) bool { _, ok := given[name]; return ok }
	r := rotationRequest{purpose: keyring.Purpose(given["--purpose"]), rotation: given["--rotation"]}
	for _, action := range []string{"dry-run", "prepare", "apply", "activate", "resume", "rollback"} {
		if !has("--" + action) {
			continue
		}
		if r.action != "" {
			return r, wrong("一次只能指定一種操作")
		}
		r.action = action
	}
	r.action = cmp.Or(r.action, "dry-run")
	one := func(actions ...string) bool { return slices.Contains(actions, r.action) }
	switch {
	case has("--purpose") && !slices.Contains(keyring.Purposes, r.purpose):
		return r, wrong("不支援的用途：%s", r.purpose)
	case one("activate", "resume", "rollback") && !has("--rotation"):
		return r, wrong("%s 操作需要 --rotation=<id>", r.action)
	case one("dry-run", "prepare", "apply") && !has("--purpose"):
		return r, wrong("%s 操作需要 --purpose=<用途>", r.action)
	case one("activate", "resume", "rollback") && has("--purpose"):
		return r, wrong("%s 操作請使用 --rotation，不要指定 --purpose", r.action)
	case one("apply", "activate") && !has(allReady):
		return r, wrong("%s 操作需要明確確認所有執行副本都支援 keyring：%s", r.action, allReady)
	case !one("dry-run") && !has(backupConfirmed):
		return r, wrong("%s 操作前須確認 DB 與對應 Root KEK 備份可復原：%s", r.action, backupConfirmed)
	case one("dry-run") && (has(backupConfirmed) || has(allReady) || has("--rotation")):
		return r, wrong("dry-run 不接受備份、副本確認或 rotation id")
	case one("prepare", "resume", "rollback") && has(allReady), one("prepare", "apply") && has("--rotation"):
		return r, wrong("%s 不接受副本確認旗標或多餘的 rotation id", r.action)
	}
	return r, nil
}

func rotateKey(args []string) (action, error) {
	r, err := parseRotation(args)
	return r.run, err
}

func (r rotationRequest) run(ctx context.Context, t *terminal) error {
	a, done, err := t.open(ctx)
	if err != nil {
		return err
	}
	defer done()
	keys := keyrotation.From(a.Deps)
	show := func(p keyrotation.Progress) {
		t.say("狀態=%s；已掃描=%d；已重加密=%d", p.Status, p.Scanned, p.Reencrypted)
	}
	reencrypt := func(id string) error {
		p, err := keys.Run(ctx, id, show, nil)
		if err == nil {
			show(p)
		}
		return err
	}
	switch r.action {
	case "dry-run":
		p, err := keys.Preview(ctx, r.purpose)
		if err != nil {
			return err
		}
		t.say("用途=%s；active kid=%s", p.Purpose, p.ActiveKID)
		if p.Purpose == keyring.PurposeJWT {
			t.say("JWT 不需資料庫重加密；新 Token 將使用新 key，舊 Token 仍由 previous/legacy key 驗證。")
		} else {
			t.say("待重新加密資料列：%d", p.Rows)
		}
		t.say("[dry-run] 未變更資料。")
	case "prepare":
		id, err := keys.Prepare(ctx, r.purpose)
		if err != nil {
			return err
		}
		t.say("已建立 pending 輪換；rotation id=%s。尚未切換 active key。", id)
	case "apply":
		id, err := keys.Prepare(ctx, r.purpose)
		if err != nil {
			return err
		}
		t.say("已建立 pending 輪換；rotation id=%s。", id)
		if err := keys.Activate(ctx, id, true); err != nil {
			return err
		}
		t.say("已切換 active key，開始批次重加密。")
		return reencrypt(id)
	case "activate":
		if err := keys.Activate(ctx, r.rotation, true); err != nil {
			return err
		}
		t.say("已啟用輪換 %s，開始批次重加密。", r.rotation)
		return reencrypt(r.rotation)
	case "resume":
		return reencrypt(r.rotation)
	case "rollback":
		if err := keys.Rollback(ctx, r.rotation); err != nil {
			return err
		}
		t.say("已回滾輪換 %s 的 active key 指標；已重加密資料仍以 previous key 保留可讀。", r.rotation)
	}
	return nil
}

const rootKEKUsage = `用法：
  assetpilot rootkek:openbao --status
  assetpilot rootkek:openbao --rewrap

--status 顯示目前 Root KEK 供應者設定、是否已在 OpenBao 建立包裝後的 root KEK，並測試連線；不會建立或變更任何金鑰。
--rewrap 將資料庫中已包裝的 root KEK 更新到 OpenBao 目前的金鑰版本；不影響任何用途金鑰、不會變更明文 root KEK。
只有 KEYRING_ROOT_KEK_PROVIDER=openbao 時才需要本工具；預設（env）供應者不受影響。`

func rootKEK(args []string) (action, error) {
	given, err := parse(args, map[string]bool{"--status": false, "--rewrap": false})
	if err == nil && len(given) != 1 {
		err = wrong("請選擇 --status 或 --rewrap 其中一種操作")
	}
	_, rewrap := given["--rewrap"]
	return func(ctx context.Context, t *terminal) error { return t.rootKEK(ctx, rewrap) }, err
}

func (t *terminal) rootKEK(ctx context.Context, rewrap bool) error {
	a, done, err := t.open(ctx)
	if err != nil {
		return err
	}
	defer done()
	ring, ok := a.Deps.Keys.(*keyring.DB)
	if !ok {
		return errors.New("這個金鑰環不支援 root KEK 供應者")
	}
	if rewrap {
		result, err := ring.RewrapRootKEK(ctx)
		if err == nil {
			t.say("%s", result.Message)
		}
		return err
	}
	s, err := ring.RootKEKStatus(ctx)
	if err != nil {
		return err
	}
	t.say("Root KEK provider = %s", s.Provider)
	if s.Provider != "openbao" {
		t.say("目前使用 env 供應者；KEYRING_ROOT_KEK 直接由部署環境變數提供。")
		return nil
	}
	updated := "尚未建立"
	if s.UpdatedAt > 0 {
		updated = usertime.ISOMillis(s.UpdatedAt)
	}
	t.say("OpenBao 設定齊全 = %t\n已建立包裝後的 root KEK = %t\n最後更新時間 = %s", s.Configured, s.Wrapped, updated)
	if err := ring.TestOpenBao(ctx); err != nil {
		return err
	}
	t.say("OpenBao 連線正常（/sys/health 回應成功）")
	return nil
}

const migrateExportUsage = `用法：
  assetpilot migrate:export --output=<檔案.apm> [--key-file=<金鑰檔>] [--generate-key]

金鑰以環境變數 ASSETPILOT_MIGRATION_KEY（base64，32 bytes）或 --key-file 提供，不接受命令列明文。
--generate-key 會產生一次性搬遷金鑰並寫入 <output>.key（權限 600）。`

// migrationKey 讀取搬遷金鑰。沒有指定檔案時用環境變數。
func (t *terminal) migrationKey(file string) ([]byte, error) {
	raw := t.env.Get("ASSETPILOT_MIGRATION_KEY")
	if file != "" {
		b, err := os.ReadFile(file)
		if err != nil {
			return nil, wrong("讀不到搬遷金鑰檔：%v", err)
		}
		raw = string(b)
	}
	key, err := backup.ParseMigrationKey(raw)
	if err != nil {
		return nil, usageError(err.Error())
	}
	return key, nil
}

func migrateExport(args []string) (action, error) {
	given, err := parse(args, map[string]bool{"--output": true, "--key-file": true, "--generate-key": false})
	_, generate := given["--generate-key"]
	switch {
	case err != nil:
	case given["--output"] == "":
		err = wrong("選項 --output 缺少值")
	case generate && given["--key-file"] != "":
		err = wrong("不支援同時指定 --generate-key 與 --key-file")
	}
	return func(ctx context.Context, t *terminal) error {
		return t.migrateExport(ctx, given["--output"], given["--key-file"], generate)
	}, err
}

func (t *terminal) migrateExport(ctx context.Context, output, keyFile string, generate bool) (err error) {
	if output, err = filepath.Abs(output); err != nil {
		return err
	}
	// 兩個檔案都不覆寫，也都先確認能建立，才開始匯出。
	var created []string
	defer func() {
		if err != nil {
			for _, path := range created { // 不完整的搬遷包不能留著
				_ = os.Remove(path)
			}
		}
	}()
	create := func(path string) (*os.File, error) {
		f, err := os.OpenFile(path, os.O_CREATE|os.O_EXCL|os.O_WRONLY, 0o600)
		if errors.Is(err, os.ErrExist) {
			return nil, wrong("不支援覆寫既有檔案：%s", path)
		}
		if err != nil {
			return nil, wrong("無法建立檔案：%v", err)
		}
		created = append(created, path)
		return f, nil
	}
	archive, err := create(output)
	if err != nil {
		return err
	}
	defer func() { _ = archive.Close() }()
	if generate {
		keyFile = output + ".key"
		f, err := create(keyFile)
		if err != nil {
			return err
		}
		_, err = fmt.Fprintln(f, backup.GenerateMigrationKey())
		if err = errors.Join(err, f.Sync(), f.Close()); err != nil {
			return plainError{err}
		}
	}
	key, err := t.migrationKey(keyFile)
	if err != nil {
		return err
	}
	a, done, err := t.open(ctx)
	if err != nil {
		return err
	}
	defer done()
	stats, err := keyrotation.From(a.Deps).ExportMigration(ctx, archive, key)
	if err = cmp.Or(err, archive.Sync()); err != nil {
		return plainError{fmt.Errorf("搬遷匯出失敗：%w", err)}
	}
	t.say("已建立搬遷包：%s", output)
	t.say("照片金鑰=%d；Webhook secret=%d；SQL bytes=%d", stats.PhotoDEKs, stats.WebhookSecrets, stats.SQLBytes)
	if generate {
		t.say("搬遷金鑰已寫入：%s（請與搬遷包分開保管）", keyFile)
	}
	return nil
}

const migrateImportUsage = `用法：
  assetpilot migrate:import --input=<檔案.apm> [--key-file=<金鑰檔>]

需先設定全新資料庫與新的 Root KEK（KEYRING_ROOT_KEK，或 KEYRING_ROOT_KEK_PROVIDER=openbao 及 OpenBao 設定）。搬遷金鑰以環境變數 ASSETPILOT_MIGRATION_KEY 或 --key-file 提供。
匯入會取代目標資料庫內容；失敗時自動還原匯入前狀態。匯入前的副本放在 ASSETPILOT_MIGRATION_BACKUP_DIR，沒有設定時放在 backups 資料夾。`

func migrateImport(args []string) (action, error) {
	given, err := parse(args, map[string]bool{"--input": true, "--key-file": true})
	if err == nil && given["--input"] == "" {
		err = wrong("選項 --input 缺少值")
	}
	return func(ctx context.Context, t *terminal) error {
		return t.migrateImport(ctx, given["--input"], given["--key-file"])
	}, err
}

func (t *terminal) migrateImport(ctx context.Context, input, keyFile string) error {
	key, err := t.migrationKey(keyFile)
	if err != nil {
		return err
	}
	archive, err := os.Open(input)
	if err != nil {
		return wrong("讀不到搬遷包：%v", err)
	}
	defer func() { _ = archive.Close() }()
	info, err := archive.Stat()
	if err != nil {
		return err
	}
	a, done, err := t.open(ctx)
	if err != nil {
		return err
	}
	defer done()
	dir := cmp.Or(t.env.Get("ASSETPILOT_MIGRATION_BACKUP_DIR"), "backups")
	stats, err := keyrotation.From(a.Deps).ImportMigration(ctx, archive, info.Size(), key, dir)
	if err != nil {
		return plainError{fmt.Errorf("搬遷匯入失敗：%w", err)}
	}
	t.say("搬遷匯入完成，已使用新 keyring 重新加密並驗證。")
	t.say("照片金鑰=%d；Webhook secret=%d；SQL bytes=%d", stats.PhotoDEKs, stats.WebhookSecrets, stats.SQLBytes)
	t.say("舊環境的 PHOTO_MASTER_KEY、API_TOKEN_ENCRYPTION_KEY、JWT_SECRET 可銷毀；舊 JWT 已失效，使用者需重新登入。")
	t.say("正在執行的 AssetPilot 請重新啟動，才會改用新的金鑰。")
	return nil
}

const masterKeyUsage = `用法：
  assetpilot rotate-photo-master-key            只檢查，不寫入
  assetpilot rotate-photo-master-key --apply    實際更換

只給還沒啟用金鑰環（KEYRING_ENABLE）的安裝使用。新的金鑰放在 PHOTO_MASTER_KEY，舊的放在 PHOTO_MASTER_KEY_OLD。
只更換包住每個人照片金鑰的那一層，照片本身不動。可以重複執行。`

func rotateMasterKey(args []string) (action, error) {
	given, err := parse(args, map[string]bool{"--apply": false})
	_, apply := given["--apply"]
	return func(ctx context.Context, t *terminal) error { return t.rotateMasterKey(ctx, apply) }, err
}

func (t *terminal) rotateMasterKey(ctx context.Context, apply bool) error {
	r, err := keyrotation.RotateMasterKey(ctx, t.env, apply)
	if err != nil {
		if store.IsUnavailable(err) {
			return err
		}
		return plainError{err}
	}
	t.say("掃描 user_photo_keys：%d 列", r.Scanned)
	if n := len(r.Failed); n > 0 {
		return plainError{fmt.Errorf("有 %d 列無法用舊或新金鑰解開，已中止（未寫入任何資料）：%s", n, strings.Join(r.Failed[:min(n, 20)], "、"))}
	}
	t.say("待輪替：%d 列；已是新金鑰、略過：%d 列", r.Pending, r.Already)
	switch {
	case r.Pending == 0:
		t.say("沒有需要輪替的列，結束。")
	case !apply:
		t.say("[dry-run] 以上為預覽，未寫入任何資料。加上 --apply 才會實際更新。")
	default:
		t.say("已完成輪替：%d 列已用新主金鑰重新包覆。請驗證照片可正常開啟後，再將 PHOTO_MASTER_KEY_OLD 自環境移除。", r.Pending)
	}
	return nil
}
