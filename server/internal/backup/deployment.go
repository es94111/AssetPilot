package backup

import (
	"context"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json/v2"
	"errors"
	"io"
	"io/fs"
	"os"
	"path/filepath"
	"regexp"
	"slices"
	"strings"
	"time"

	"github.com/es94111/AssetPilot/server/internal/config"
	"github.com/es94111/AssetPilot/server/internal/sealed"
	"github.com/es94111/AssetPilot/server/internal/store"
)

// 保存應用程式的資料目錄、設定與憑證檔，對應 lib/resticBackupCapture.ts 的 captureDeployment。

var (
	deploymentPrefixes = []string{
		"APP_", "APPLE_", "JWT_", "KEYRING_", "OPENBAO_", "VAPID_", "FCM_", "APNS_", "PHOTO_MASTER_KEY",
		"TRANSACTION_PHOTO_", "MEGA_S4_", "S3_", "GOOGLE_", "CLOUDFLARE_TURNSTILE_",
		"PLAY_INTEGRITY_", "RECEIPT_OCR_", "SMTP_", "RESEND_", "EMAIL_", "POSTGRES_", "DATABASE_", "PGSSL",
	}
	deploymentFields = []string{
		"API_TOKEN_ENCRYPTION_KEY", "RECOVERY_CODE_LEGACY_PEPPER", "NOTIFICATION_AI_SETTINGS_KEY",
		"INVOS_CONNECTION_ENCRYPTION_KEY",
		sealed.RecipientVar, "DIRECT_URL", "ENV_PATH", "SSL_PATH", "SSL_CERT_FILE", "NODE_EXTRA_CA_CERTS",
		"ALLOWED_ORIGINS", "ADMIN_EMAIL", "ADMIN_IP_ALLOWLIST", "TRUST_PROXY", "SESSION_IDLE_TIMEOUT_DAYS",
		"EXCHANGE_RATE_API_KEY", "IPINFO_TOKEN", "TWSE_MAX_CONCURRENCY", "PORT", "LOG_LEVEL", "INVITED_REGISTRATION",
	}
	interruptedWrite = regexp.MustCompile(`^\d+\.[a-f0-9-]{36}\.tmp$`)
	errAppData       = errors.New("應用程式資料含有不能備份的項目")
)

// deployable 對應 applicationEnvironment 的篩選。使用 OpenBao 時，它的憑證和解開的根金鑰都不能存進備份。
func deployable(name string, openBao bool) bool {
	if name == "OPENBAO_TOKEN" || openBao && name == "KEYRING_ROOT_KEK" {
		return false
	}
	return slices.Contains(deploymentFields, name) ||
		slices.ContainsFunc(deploymentPrefixes, func(p string) bool { return strings.HasPrefix(name, p) })
}

type tlsFile struct {
	OriginalPath string `json:"originalPath"`
	File         string `json:"file"`
}

type deployment struct {
	EnvPath            string            `json:"envPath"`
	DataRoot           string            `json:"dataRoot"`
	SSLRoot            string            `json:"sslRoot"`
	FileEnvironment    map[string]string `json:"fileEnvironment"`
	RuntimeEnvironment map[string]string `json:"runtimeEnvironment"`
	ExternalTLSFiles   []tlsFile         `json:"externalTlsFiles"`
	// Sealed 只在設定了備份公鑰時才有，這時設定值都在上鎖的檔案裡。
	Sealed *sealedSettings `json:"sealed,omitzero"`
}

func absEnv(env config.Env, name, fallback string) (string, error) {
	return filepath.Abs(orDefault(env.Get(name), fallback))
}

// captureDeployment 設定了備份公鑰時，先把所有內容放進 secretsDir，最後整個上鎖。
// 公鑰無效就失敗，不能照舊寫成明文，管理員會以為已經上鎖。
func captureDeployment(ctx context.Context, env config.Env, dir string) error {
	recipient, err := sealed.Recipient(env)
	if err != nil {
		return errBackupRecipient
	}
	plain := dir
	if recipient != nil {
		dir = filepath.Join(plain, secretsDir)
		if err := os.Mkdir(dir, 0o700); err != nil {
			return err
		}
	}
	envPath, err := absEnv(env, "ENV_PATH", "/app/data/.env")
	if err != nil {
		return err
	}
	dataRoot, err := absEnv(env, "ASSETPILOT_RESTIC_DATA_DIR", "/app/data")
	if err != nil {
		return err
	}
	sslRoot, err := absEnv(env, "SSL_PATH", filepath.Join(dataRoot, "SSL"))
	if err != nil {
		return err
	}
	saved, err := os.ReadFile(envPath)
	if err != nil && !errors.Is(err, fs.ErrNotExist) {
		return err
	}
	if cwd, err := os.Getwd(); err != nil || dataRoot == cwd || dataRoot == filepath.Dir(dataRoot) {
		return errors.Join(errAppData, err)
	}
	if err := copyTree(ctx, dataRoot, filepath.Join(dir, "data"), envPath); err != nil {
		return err
	}
	if !within(dataRoot, sslRoot) {
		if _, err := os.Lstat(sslRoot); err == nil {
			err = copyTree(ctx, sslRoot, filepath.Join(dir, "external-ssl"), envPath)
			if err != nil {
				return err
			}
		} else if !errors.Is(err, fs.ErrNotExist) {
			return err
		}
	}
	d := deployment{EnvPath: envPath, DataRoot: dataRoot, SSLRoot: sslRoot, FileEnvironment: map[string]string{}, RuntimeEnvironment: map[string]string{}}
	openBao := strings.ToLower(strings.TrimSpace(env.Get("KEYRING_ROOT_KEK_PROVIDER"))) == "openbao"
	for name, value := range parseDotenv(strings.ToValidUTF8(string(saved), "\ufffd")) {
		if deployable(name, openBao) {
			d.FileEnvironment[name] = value
		}
	}
	for _, name := range env.Names() {
		if deployable(name, openBao) {
			d.RuntimeEnvironment[name] = env.Get(name)
		}
	}
	if d.ExternalTLSFiles, err = captureTLSFiles(ctx, env, dir, []string{dataRoot, sslRoot}, envPath); err != nil {
		return err
	}
	if err := writeDeployment(dir, d); err != nil || recipient == nil {
		return err
	}
	return sealDeployment(ctx, plain, d, recipient, env)
}

func writeDeployment(dir string, d deployment) error {
	b, err := json.Marshal(d, json.Deterministic(true))
	if err != nil {
		return err
	}
	return os.WriteFile(filepath.Join(dir, "deployment.json"), b, 0o600)
}

func within(dir, file string) bool {
	relative, err := filepath.Rel(dir, file)
	return err == nil && filepath.IsLocal(relative)
}

// isEnvArtifact 認出設定檔、它的鎖與寫到一半的暫存檔。篩選過的設定只存在 deployment.json。
func isEnvArtifact(source, envPath string) bool {
	for _, file := range []string{envPath, filepath.Join(filepath.Dir(source), ".env")} {
		rest, ok := strings.CutPrefix(source, file)
		if ok && (rest == "" || rest == ".lock" || strings.HasPrefix(rest, ".lock.stale-") ||
			strings.HasPrefix(rest, ".") && interruptedWrite.MatchString(rest[1:])) {
			return true
		}
	}
	return false
}

// copyTree 複製整個目錄，保留權限與修改時間。遇到捷徑或特殊檔案就失敗，
// 備份缺了東西卻顯示成功，還原時才發現就來不及了。
//
// 列出之後、讀取之前被刪除的檔案直接略過，那是正常的使用，例如使用者刪除照片。
func copyTree(ctx context.Context, source, target, envPath string) error {
	type stamp struct {
		path string
		time time.Time
	}
	var dirs []stamp
	vanished := func(file string, err error) bool { return file != source && errors.Is(err, fs.ErrNotExist) }
	err := filepath.WalkDir(source, func(file string, entry fs.DirEntry, err error) error {
		if ctx.Err() != nil {
			return ctx.Err()
		}
		if vanished(file, err) {
			return nil
		}
		if err != nil {
			return err
		}
		if entry.Name() == ".cache" || isEnvArtifact(file, envPath) {
			if entry.IsDir() {
				return filepath.SkipDir
			}
			return nil
		}
		info, err := entry.Info()
		if vanished(file, err) {
			return nil
		}
		if err != nil {
			return err
		}
		relative, err := filepath.Rel(source, file)
		if err != nil {
			return err
		}
		to := filepath.Join(target, relative)
		switch {
		case info.IsDir():
			dirs = append(dirs, stamp{to, info.ModTime()})
			return os.MkdirAll(to, info.Mode().Perm()|0o700)
		case info.Mode().IsRegular():
			in, err := os.Open(file)
			if vanished(file, err) {
				return nil
			}
			if err != nil {
				return err
			}
			if err := copyTo(in, to, info.Mode().Perm()); err != nil {
				return err
			}
			return os.Chtimes(to, info.ModTime(), info.ModTime())
		}
		return errAppData
	})
	if err != nil {
		return err
	}
	for _, d := range slices.Backward(dirs) { // 放入檔案會改變目錄的時間，最後才還原
		if err := os.Chtimes(d.path, d.time, d.time); err != nil {
			return err
		}
	}
	return nil
}

func copyFile(source, target string, mode fs.FileMode) error {
	in, err := os.Open(source)
	if err != nil {
		return err
	}
	return copyTo(in, target, mode)
}

// copyTo 把 in 寫到新檔案並關閉它。
func copyTo(in *os.File, target string, mode fs.FileMode) error {
	defer func() { _ = in.Close() }()
	out, err := os.OpenFile(target, os.O_WRONLY|os.O_CREATE|os.O_EXCL, mode)
	if err != nil {
		return err
	}
	_, err = io.Copy(out, in)
	return errors.Join(err, out.Close())
}

// tlsReferences 列出設定指到的憑證與私鑰檔，都是絕對路徑。
func tlsReferences(env config.Env) ([]string, error) {
	var files []string
	for _, reference := range slices.Concat([]string{env.Get("NODE_EXTRA_CA_CERTS"), env.Get("SSL_CERT_FILE")},
		store.TLSFiles(env.Get("DATABASE_URL")), store.TLSFiles(env.Get("DIRECT_URL"))) {
		if reference == "" {
			continue
		}
		file, err := filepath.Abs(reference)
		if err != nil {
			return nil, err
		}
		files = append(files, file)
	}
	return files, nil
}

// captureTLSFiles 對應 captureExternalTlsFiles：資料目錄以外的憑證檔也要保存，否則還原後連不上資料庫。
func captureTLSFiles(ctx context.Context, env config.Env, dir string, covered []string, envPath string) ([]tlsFile, error) {
	references, err := tlsReferences(env)
	if err != nil {
		return nil, err
	}
	files, seen := []tlsFile{}, map[string]bool{}
	for _, original := range references {
		if seen[original] || slices.ContainsFunc(covered, func(root string) bool { return within(root, original) }) {
			continue
		}
		seen[original] = true
		if err := ctx.Err(); err != nil {
			return nil, err
		}
		source, err := filepath.EvalSymlinks(original)
		if err != nil {
			return nil, err
		}
		info, err := os.Stat(source)
		if err != nil {
			return nil, err
		}
		if isEnvArtifact(original, envPath) || isEnvArtifact(source, envPath) || !info.Mode().IsRegular() {
			return nil, errAppData
		}
		file := "external-tls/" + hexSum([]byte(original))
		if err := os.MkdirAll(filepath.Join(dir, "external-tls"), 0o700); err != nil {
			return nil, err
		}
		if err := copyFile(source, filepath.Join(dir, file), 0o600); err != nil {
			return nil, err
		}
		files = append(files, tlsFile{original, file})
	}
	return files, nil
}

func hexSum(b []byte) string {
	sum := sha256.Sum256(b)
	return hex.EncodeToString(sum[:])
}

// parseDotenv 對應 node:util 的 parseEnv。和啟動時讀取設定的規則不同，會處理引號與行尾註解。
func parseDotenv(input string) map[string]string {
	const space = " \t\n"
	values := map[string]string{}
	content := strings.Trim(strings.ReplaceAll(input, "\r", ""), space)
	nextLine := func() {
		_, rest, _ := strings.Cut(content, "\n")
		content = strings.Trim(rest, space)
	}
	for content != "" {
		if content[0] == '\n' || content[0] == '#' {
			// Node 在註解、空行和引號後面不會去掉下一行開頭的空白，縮排的註解會被當成設定，照樣重現。
			_, content, _ = strings.Cut(content, "\n")
			continue
		}
		equal, newline := strings.IndexByte(content, '='), strings.IndexByte(content, '\n')
		if equal < 0 || newline >= 0 && equal > newline {
			nextLine()
			continue
		}
		key := strings.Trim(content[:equal], space)
		content = content[equal+1:]
		if content == "" || content[0] == '\n' {
			values[key] = ""
			content = strings.TrimPrefix(content, "\n")
			continue
		}
		if key == "" {
			continue
		}
		key = strings.TrimPrefix(key, "export ") // 沒有值的那一行會保留這個字首
		content = strings.Trim(content, space)
		if content == "" {
			values[key] = ""
			break
		}
		if quote := content[0]; quote == '"' || quote == '\'' || quote == '`' {
			if value, rest, ok := strings.Cut(content[1:], string(quote)); ok {
				if quote == '"' {
					value = strings.ReplaceAll(value, `\n`, "\n")
				}
				values[key] = value
				_, content, _ = strings.Cut(rest, "\n")
				continue
			}
		}
		value, _, _ := strings.Cut(content, "\n")
		if quote := content[0]; quote != '"' && quote != '\'' && quote != '`' {
			value, _, _ = strings.Cut(value, "#")
			value = strings.Trim(value, space)
		}
		values[key] = value
		nextLine()
	}
	return values
}
