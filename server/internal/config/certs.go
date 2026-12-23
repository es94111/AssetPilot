package config

import (
	"crypto/x509"
	"errors"
	"os"
)

// ExtraCAs 回傳系統憑證加上 NODE_EXTRA_CA_CERTS 檔案裡的憑證。Go 不認得這個變數，
// 使用自簽憑證的部署要靠它連線。
//
// 沒有設定時回傳 nil，代表只用系統憑證。讀不到檔案時也是 nil，並附上錯誤：
// Node 遇到時只警告，連線仍照一般憑證檢查。
func ExtraCAs(env Env) (*x509.CertPool, error) {
	file := env.Get("NODE_EXTRA_CA_CERTS")
	if file == "" {
		return nil, nil
	}
	pem, err := os.ReadFile(file)
	if err != nil {
		return nil, err
	}
	roots, err := x509.SystemCertPool()
	if err != nil {
		return nil, err
	}
	if !roots.AppendCertsFromPEM(pem) {
		return nil, errors.New("NODE_EXTRA_CA_CERTS 的檔案裡沒有憑證")
	}
	return roots, nil
}
