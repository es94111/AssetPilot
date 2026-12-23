package backup

import (
	"errors"
	"os"
	"slices"
	"strings"

	"github.com/es94111/AssetPilot/server/internal/config"
)

// systemCAFiles 和 crypto/x509 在 Linux 尋找的位置相同，用第一個存在的。
var systemCAFiles = []string{
	"/etc/ssl/certs/ca-certificates.crt",
	"/etc/pki/tls/certs/ca-bundle.crt",
	"/etc/ssl/ca-bundle.pem",
	"/etc/pki/tls/cacert.pem",
	"/etc/pki/ca-trust/extracted/pem/tls-ca-bundle.pem",
	"/etc/ssl/cert.pem",
}

// needsSystemCAs 回答是否要檢查憑證，但連線字串沒有指定信任哪一份。
func needsSystemCAs(variables []string) bool {
	return slices.Contains(variables, "PGSSLMODE=verify-full") &&
		!slices.ContainsFunc(variables, func(v string) bool { return strings.HasPrefix(v, "PGSSLROOTCERT=") })
}

// writeSystemCAs 對應 getCACertificates('default')：把系統憑證和 NODE_EXTRA_CA_CERTS 寫成一個檔案。
// pg_dump 預設只找家目錄的憑證，不寫出來就會拒絕連線。
func writeSystemCAs(env config.Env, target string) error {
	files := systemCAFiles
	if file := env.Get("SSL_CERT_FILE"); file != "" {
		files = []string{file}
	}
	var roots []byte
	for _, file := range files {
		if b, err := os.ReadFile(file); err == nil {
			roots = b
			break
		}
	}
	if len(roots) == 0 {
		return errors.New("找不到系統的憑證檔")
	}
	if file := env.Get("NODE_EXTRA_CA_CERTS"); file != "" {
		// 讀不到時和建立連線的規則相同，只用系統憑證。
		if extra, err := os.ReadFile(file); err == nil {
			roots = append(append(roots, '\n'), extra...)
		}
	}
	return os.WriteFile(target, roots, 0o600)
}
