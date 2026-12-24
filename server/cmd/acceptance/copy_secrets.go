package main

import (
	"bytes"
	"crypto/hmac"
	"crypto/sha256"
	"encoding/base64"
	"encoding/hex"
	"fmt"
	"log/slog"
	"net/http"
	"path/filepath"
	"slices"
	"strings"
	"time"

	"github.com/es94111/AssetPilot/server/internal/attachments"
	"github.com/es94111/AssetPilot/server/internal/config"
	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/keyring"
	"github.com/es94111/AssetPilot/server/internal/webhooks"
)

// checkSecrets 逐筆解開資料庫裡加密的內容。解得開才代表設定檔的金鑰完整，v7 換上去之後讀得到。
func (r *copyRun) checkSecrets() {
	ring := r.ring()
	r.checkKeyring(ring)
	r.checkPhotoKeys(ring)
	r.checkPhotos()
	d := &core.Deps{Env: r.env, Store: r.db(dbNew), Keys: ring, Now: time.Now, HTTP: http.DefaultClient, Log: slog.New(slog.DiscardHandler)}
	type secret struct{ User, Payload, Prefix string }
	tally(r, "Webhook 簽章密鑰", "API_TOKEN_ENCRYPTION_KEY（或 KEYRING_ROOT_KEK）", collect[secret](r, dbNew, "SELECT user_id, secret_encrypted, secret_prefix FROM webhook_subscriptions ORDER BY id"),
		func(s secret) (string, bool) {
			plain, err := webhooks.DecryptSecret(r.ctx, d, s.Payload)
			return s.User, err == nil && plain != "" && strings.HasPrefix(plain, s.Prefix)
		})
	tally(r, "AI 服務金鑰", "NOTIFICATION_AI_SETTINGS_KEY", collect[secret](r, dbNew, "SELECT '', key_encrypted, '' FROM notification_ai_settings WHERE key_encrypted <> ''"),
		func(s secret) (string, bool) {
			plain, err := keyring.DecryptSecret(s.Payload, strings.ToLower(strings.TrimSpace(r.env.Get("NOTIFICATION_AI_SETTINGS_KEY"))))
			return "", err == nil && plain != ""
		})
	tally(r, "發票存摺連線", "INVOS_CONNECTION_ENCRYPTION_KEY", collect[secret](r, dbNew, "SELECT user_id, token_ciphertext, '' FROM invos_connections WHERE token_ciphertext <> '' ORDER BY user_id"),
		func(s secret) (string, bool) {
			master, _ := base64.StdEncoding.DecodeString(strings.TrimSpace(r.env.Get("INVOS_CONNECTION_ENCRYPTION_KEY")))
			mac := hmac.New(sha256.New, master)
			mac.Write([]byte("assetpilot:invos-connection:v1:" + s.User))
			plain, err := keyring.DecryptSecret(s.Payload, hex.EncodeToString(mac.Sum(nil)))
			return s.User, len(master) == 32 && err == nil && plain != ""
		})
	type public struct{ Key string }
	tally(r, "推播金鑰", "VAPID_PUBLIC_KEY 與 VAPID_PRIVATE_KEY", collect[public](r, dbNew, "SELECT public_key FROM web_push_vapid_config"),
		func(p public) (string, bool) {
			return "", p.Key == r.env.Get("VAPID_PUBLIC_KEY") && config.ValidVAPIDKeyPair(p.Key, r.env.Get("VAPID_PRIVATE_KEY"))
		})
	r.checkThirdParty()
}

// tally 逐筆檢查並計數。open 回傳擁有者與是否成功。
func tally[T any](r *copyRun, what, key string, rows []T, open func(T) (string, bool)) {
	var bad []int
	for _, row := range rows {
		if user, ok := open(row); !ok {
			bad = append(bad, r.number(user))
		}
	}
	switch {
	case len(rows) == 0:
		r.report.note("沒有%s，這一項沒有檢查到", what)
	case len(bad) == 0:
		r.report.pass("加密資料", fmt.Sprintf("%s：%d 筆都解得開", what, len(rows)))
	default:
		r.report.problem("加密資料", fmt.Sprintf("%s：%d 筆中有 %d 筆解不開%s。請確認設定檔的 %s", what, len(rows), len(bad), owners(bad), key))
	}
}

func owners(numbers []int) string {
	var names []string
	seen := map[int]bool{}
	for _, n := range numbers {
		if n > 0 && !seen[n] {
			seen[n] = true
			names = append(names, fmt.Sprintf("使用者 %d", n))
		}
	}
	if len(names) == 0 {
		return ""
	}
	return "（" + strings.Join(names, "、") + "）"
}

// checkRootKey 在啟動任何版本以前先確認根金鑰。根金鑰不對時兩個版本都無法啟動，其他檢查沒有意義。
func (r *copyRun) checkRootKey() {
	if r.pg.query(dbOld, "SELECT to_regclass('public.keyring_control') IS NOT NULL AND to_regclass('public.keyring_keys') IS NOT NULL") != "t" ||
		r.pg.query(dbOld, "SELECT count(*) FROM keyring_control WHERE enabled = 1") == "0" {
		return
	}
	for _, purpose := range keyring.Purposes {
		_, _, err := r.ring().Active(r.ctx, purpose)
		r.check(err == nil, "資料庫的金鑰環解不開。請確認金鑰設定檔的 KEYRING_ROOT_KEK 是正式環境的那一把")
	}
}

// checkKeyring 解開金鑰環裡每一把仍在使用的金鑰。
func (r *copyRun) checkKeyring(ring *keyring.DB) {
	enabled, err := ring.Enabled(r.ctx)
	r.check(err == nil, "無法讀取金鑰環")
	if !enabled {
		r.report.note("正式環境沒有啟用金鑰環，資料直接用設定檔裡的金鑰加密")
		return
	}
	type key struct{ KID, Purpose string }
	tally(r, "金鑰環", "KEYRING_ROOT_KEK", collect[key](r, dbNew, "SELECT kid, purpose FROM keyring_keys WHERE status IN ('active', 'previous')"),
		func(k key) (string, bool) {
			_, err := ring.ByID(r.ctx, keyring.Purpose(k.Purpose), k.KID)
			return "", err == nil
		})
}

func (r *copyRun) checkPhotoKeys(ring *keyring.DB) {
	enabled, err := ring.Enabled(r.ctx)
	r.check(err == nil, "無法讀取金鑰環")
	tally(r, "照片金鑰", "PHOTO_MASTER_KEY（或 KEYRING_ROOT_KEK）", collect[dbq.UserPhotoKey](r, dbNew, "SELECT user_id, wrapped_dek, iv, tag, key_id, created_at FROM user_photo_keys ORDER BY user_id"),
		func(k dbq.UserPhotoKey) (string, bool) {
			dek, err := attachments.UnwrapDEK(r.ctx, ring, r.env, k, enabled)
			return k.UserID, err == nil && len(dek) == 32
		})
}

type photoRow struct{ ID, User, Tx, Storage, Path, Bucket string }

// checkPhotos 用兩個版本開啟每一張照片。存在 S3 的照片只有輸入是 Restic 快照時才有檔案。
func (r *copyRun) checkPhotos() {
	rows := collect[photoRow](r, dbNew, "SELECT id, user_id, transaction_id, storage, coalesce(local_path, ''), coalesce(bucket, '') FROM transaction_attachments ORDER BY id")
	byStorage := map[string][]photoRow{}
	for _, p := range rows {
		byStorage[p.Storage] = append(byStorage[p.Storage], p)
	}
	for storage, list := range byStorage {
		switch {
		case storage == "local" && r.photoFolder() != "":
			tally(r, "本機照片", "PHOTO_MASTER_KEY（或 KEYRING_ROOT_KEK），以及照片資料夾是不是完整", list, r.openPhoto)
		case storage == "local":
			r.report.note("有 %d 張本機照片，但沒有用 -photos 提供檔案，只檢查了照片金鑰", len(list))
		default:
			r.checkRemotePhotos(list)
		}
	}
}

func (r *copyRun) openPhoto(p photoRow) (string, bool) {
	who, ledger := r.reader(p.User)
	if who == nil {
		return p.User, true // 帳號已停用，沒有人能開啟
	}
	path := "/api/transactions/" + p.Tx + "/attachments/" + p.ID + "/file"
	before, err1 := r.old.get(path, who, ledger)
	after, err2 := r.new.get(path, who, ledger)
	return p.User, err1 == nil && err2 == nil && before.status == 200 && after.status == 200 && bytes.Equal(before.body, after.body) &&
		before.header.Get("Content-Type") == after.header.Get("Content-Type") && isImage(after.body)
}

// isImage 確認送出的是解開後的圖片，不是密文。
func isImage(b []byte) bool {
	kind := http.DetectContentType(b)
	return strings.HasPrefix(kind, "image/") || len(b) > 12 && string(b[4:8]) == "ftyp" // HEIC 與 AVIF
}

// reader 找一位能讀取這份資料的啟用中使用者。
func (r *copyRun) reader(owner string) (*person, string) {
	for _, p := range r.people {
		for _, l := range p.ledgers {
			if p.active && l.owner == owner {
				return p, l.id
			}
		}
	}
	return nil, ""
}

// checkRemotePhotos 檢查 S3 的設定與檔案。隔離環境連不到正式的儲存桶，檔案直接由快照解密。
func (r *copyRun) checkRemotePhotos(list []photoRow) {
	set := func(names ...string) bool {
		for _, name := range names {
			if r.values[name] == "" && !slices.Contains(r.named, name) {
				return false
			}
		}
		return true
	}
	own := set("TRANSACTION_PHOTO_S3_ACCESS_KEY_ID", "TRANSACTION_PHOTO_S3_SECRET_ACCESS_KEY", "TRANSACTION_PHOTO_S3_BUCKET")
	mega := set("MEGA_S4_ACCESS_KEY_ID", "MEGA_S4_SECRET_ACCESS_KEY", "MEGA_S4_BUCKET")
	if !own && !mega {
		r.report.problem("加密資料", fmt.Sprintf("有 %d 張照片存在 S3，但設定檔沒有 S3 的帳號設定，換版後會打不開", len(list)))
		return
	}
	other := 0
	known := r.values["TRANSACTION_PHOTO_S3_BUCKET"] != "" || r.values["MEGA_S4_BUCKET"] != ""
	for _, p := range list {
		if known && p.Bucket != "" && p.Bucket != r.values["TRANSACTION_PHOTO_S3_BUCKET"] && p.Bucket != r.values["MEGA_S4_BUCKET"] {
			other++
		}
	}
	if other > 0 {
		r.report.note("有 %d 張照片存在和目前設定不同的儲存桶，請確認現在的 v6 打得開", other)
	}
	if r.snapshot == nil {
		r.report.note("S3 的設定都在，但 %d 張 S3 照片沒有實際開啟，只檢查了照片金鑰。改用 Restic 快照當作輸入就能逐張檢查", len(list))
		return
	}
	files := map[string]string{}
	for _, a := range r.snapshot.Attachments {
		files[a.ID] = a.File
	}
	ring := r.ring()
	enabled, err := ring.Enabled(r.ctx)
	r.check(err == nil, "無法讀取金鑰環")
	keys := map[string][]byte{}
	for _, k := range collect[dbq.UserPhotoKey](r, dbNew, "SELECT user_id, wrapped_dek, iv, tag, key_id, created_at FROM user_photo_keys") {
		if dek, err := attachments.UnwrapDEK(r.ctx, ring, r.env, k, enabled); err == nil {
			keys[k.UserID] = dek
		}
	}
	tally(r, "S3 照片（由快照解密）", "PHOTO_MASTER_KEY（或 KEYRING_ROOT_KEK）", list, func(p photoRow) (string, bool) {
		if files[p.ID] == "" || !filepath.IsLocal(files[p.ID]) {
			return p.User, false
		}
		b := r.read(filepath.Join(r.backup, files[p.ID]))
		if keyring.IsEncryptedPhoto(b) {
			b, err = keyring.DecryptPhoto(keys[p.User], b)
		}
		return p.User, err == nil && isImage(b)
	})
}

// checkThirdParty 只看設定有沒有成對，內容沒有加密，也不能在隔離環境試用。
func (r *copyRun) checkThirdParty() {
	pairs := [][]string{
		{"GOOGLE_CLIENT_ID", "GOOGLE_CLIENT_SECRET"}, {"APPLE_CLIENT_ID", "APPLE_TEAM_ID", "APPLE_KEY_ID", "APPLE_PRIVATE_KEY"},
		{"SMTP_HOST", "SMTP_USER", "SMTP_PASSWORD"}, {"CLOUDFLARE_TURNSTILE_SITE_KEY", "CLOUDFLARE_TURNSTILE_SECRET_KEY"},
		{"ASSETPILOT_RESTIC_BUCKET", "ASSETPILOT_RESTIC_ACCESS_KEY_ID", "ASSETPILOT_RESTIC_SECRET_ACCESS_KEY", "ASSETPILOT_RESTIC_PASSWORD"},
	}
	for _, names := range pairs {
		var missing []string
		for _, name := range names {
			if r.values[name] == "" {
				missing = append(missing, name)
			}
		}
		if len(missing) > 0 && len(missing) < len(names) {
			r.report.note("%s 有設定，但設定檔沒有 %s", strings.Join(names, "、"), strings.Join(missing, "、"))
		}
	}
}
