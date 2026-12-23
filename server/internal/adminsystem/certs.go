package adminsystem

import (
	"crypto"
	"crypto/x509"
	"encoding/pem"
	"errors"
	"io/fs"
	"net/http"
	"os"
	"strings"

	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/ids"
	"github.com/es94111/AssetPilot/server/internal/jsin"
)

const (
	certDir  = "Origin Certificates"
	certFile = certDir + "/server.pem"
	keyFile  = certDir + "/server.key"
	caFile   = certDir + "/cloudflare-origin-ca.pem"
)

// folder 開啟 SSL_PATH，之後的讀寫都出不了這個資料夾，連結指到外面也不行。資料夾還沒建立時回傳 nil。
func (h handlers) folder(create bool) (*os.Root, error) {
	path := h.d.Env.Get("SSL_PATH")
	if path == "" {
		path = "SSL"
	}
	if create {
		if err := os.MkdirAll(path, 0o755); err != nil {
			return nil, err
		}
	}
	root, err := os.OpenRoot(path)
	if errors.Is(err, fs.ErrNotExist) {
		return nil, nil
	}
	return root, err
}

// readCert 對應 getCertInfo，沒有檔案時回傳 nil，讀不懂時回傳原因。
func readCert(root *os.Root, name string) any {
	if root == nil {
		return nil
	}
	b, err := root.ReadFile(name)
	if errors.Is(err, fs.ErrNotExist) {
		return nil
	}
	if err == nil {
		var info certInfo
		if info, err = describe(string(b)); err == nil {
			return info
		}
	}
	return struct {
		Error string `json:"error"`
	}{"憑證格式錯誤：" + err.Error()}
}

func exists(root *os.Root, name string) bool {
	if root == nil {
		return false
	}
	_, err := root.Stat(name)
	return err == nil
}

// writeFile 先寫暫存檔再改名，中途失敗時原本的憑證仍然完整。只有伺服器自己的帳號可以讀取。
func writeFile(root *os.Root, name, content string) error {
	if err := root.MkdirAll(certDir, 0o755); err != nil {
		return err
	}
	temporary := name + "." + ids.New() + ".tmp"
	err := func() error {
		f, err := root.OpenFile(temporary, os.O_WRONLY|os.O_CREATE|os.O_EXCL, 0o600)
		if err != nil {
			return err
		}
		_, err = f.WriteString(jsin.Trim(content) + "\n")
		if err == nil {
			err = f.Sync()
		}
		return errors.Join(err, f.Close())
	}()
	if err == nil {
		err = root.Rename(temporary, name)
	}
	if err != nil {
		_ = root.Remove(temporary)
	}
	return err
}

func (h handlers) getCerts(*http.Request, auth.Identity) (*httpapi.Response, error) {
	root, err := h.folder(false)
	if err != nil {
		return nil, err
	}
	if root != nil {
		defer func() { _ = root.Close() }()
	}
	return httpapi.JSON(http.StatusOK, struct {
		OriginCert      any  `json:"originCert"`
		OriginKeyExists bool `json:"originKeyExists"`
		OriginCA        any  `json:"originCa"`
	}{readCert(root, certFile), exists(root, keyFile), readCert(root, caFile)})
}

type deployed struct {
	OK              bool  `json:"ok"`
	Cert            any   `json:"cert"`
	KeyExists       *bool `json:"keyExists,omitzero"`
	RequiresRestart bool  `json:"requiresRestart"`
}

type certAudit struct {
	CertType string `json:"cert_type"`
}

func looksLikeCert(pem string) bool {
	return strings.Contains(pem, "-----BEGIN CERTIFICATE-----") && strings.Contains(pem, "-----END CERTIFICATE-----")
}

// readKey 解析私鑰，回傳對應的公鑰。Node 只看開頭與結尾的標記，內容壞掉也回報成功，
// 管理員要等 nginx 重新啟動失敗才知道。
func readKey(text string) (crypto.PublicKey, error) {
	for rest := []byte(text); ; {
		var block *pem.Block
		if block, rest = pem.Decode(rest); block == nil {
			return nil, badRequest("私鑰格式錯誤")
		}
		if !strings.HasSuffix(block.Type, "PRIVATE KEY") { // EC 私鑰前面可能有曲線參數
			continue
		}
		if block.Type == "ENCRYPTED PRIVATE KEY" || block.Headers["DEK-Info"] != "" {
			return nil, badRequest("私鑰有密碼保護，請先移除密碼再上傳")
		}
		for _, parse := range []func([]byte) (any, error){
			x509.ParsePKCS8PrivateKey,
			func(b []byte) (any, error) { return x509.ParsePKCS1PrivateKey(b) },
			func(b []byte) (any, error) { return x509.ParseECPrivateKey(b) },
		} {
			if key, err := parse(block.Bytes); err == nil {
				if signer, ok := key.(crypto.Signer); ok {
					return signer.Public(), nil
				}
			}
		}
		return nil, badRequest("私鑰格式錯誤")
	}
}

// paired 回答憑證是不是這把公鑰的。Go 讀不懂的憑證當作相配，格式已經由 describe 檢查過。
func paired(cert string, public crypto.PublicKey) bool {
	block, _ := pem.Decode([]byte(cert))
	if block == nil {
		return true
	}
	leaf, err := x509.ParseCertificate(block.Bytes)
	if err != nil {
		return true
	}
	key, ok := leaf.PublicKey.(interface{ Equal(crypto.PublicKey) bool })
	return !ok || key.Equal(public)
}

// checkPair 確認憑證和私鑰相配。只送其中一個時（另一個是空的）和已經部署的比對，已經部署的不存在或壞掉時不擋。
func (h handlers) checkPair(cert string, public crypto.PublicKey) error {
	message := "憑證和私鑰不相配"
	if cert == "" || public == nil {
		message = "和目前已部署的憑證或私鑰不相配，請把憑證和私鑰一起上傳"
		root, err := h.folder(false)
		if err != nil || root == nil {
			return err
		}
		defer func() { _ = root.Close() }()
		if cert == "" {
			stored, _ := root.ReadFile(certFile)
			cert = string(stored)
		}
		if public == nil {
			stored, _ := root.ReadFile(keyFile)
			if public, _ = readKey(string(stored)); public == nil {
				return nil
			}
		}
	}
	if !paired(cert, public) {
		return badRequest(message)
	}
	return nil
}

// putOrigin 部署來源憑證和私鑰，兩者可以只送一個。
// 全部檢查完才寫入。Node 逐項寫入，私鑰格式錯誤時憑證已經換掉，重新啟動後兩者配不起來。
func (h handlers) putOrigin(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	body := jsin.Read(r.Body, maxBody)
	cert, hasCert := body["cert"].(string)
	key, hasKey := body["key"].(string)
	if hasCert {
		if !looksLikeCert(cert) {
			return nil, badRequest("憑證格式錯誤")
		}
		if _, err := describe(cert); err != nil {
			return nil, badRequest("憑證解析失敗：" + err.Error())
		}
	}
	var public crypto.PublicKey
	if hasKey {
		var err error
		if public, err = readKey(key); err != nil {
			return nil, err
		}
	}
	if hasCert || hasKey {
		if err := h.checkPair(cert, public); err != nil {
			return nil, err
		}
	}
	root, err := h.folder(hasCert || hasKey)
	if err != nil {
		return nil, err
	}
	if root != nil {
		defer func() { _ = root.Close() }()
	}
	var kinds []string
	if hasCert {
		if err := writeFile(root, certFile, cert); err != nil {
			return nil, err
		}
		kinds = append(kinds, "cert")
	}
	if hasKey {
		if err := writeFile(root, keyFile, key); err != nil {
			return nil, err
		}
		kinds = append(kinds, "key")
	}
	if len(kinds) == 0 {
		kinds = []string{"none"}
	}
	h.d.Audit.SensitiveAction(r, id, "admin.cert.deploy", "success", certAudit{strings.Join(kinds, "+")})
	keyExists := exists(root, keyFile)
	return httpapi.JSON(http.StatusOK, deployed{true, readCert(root, certFile), &keyExists, true})
}

func (h handlers) putCA(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	cert, _ := jsin.Read(r.Body, maxBody)["cert"].(string)
	if !looksLikeCert(cert) {
		return nil, badRequest("Origin CA 憑證格式錯誤，需為 PEM 格式")
	}
	if _, err := describe(cert); err != nil {
		return nil, badRequest("Origin CA 憑證解析失敗：" + err.Error())
	}
	root, err := h.folder(true)
	if err != nil {
		return nil, err
	}
	defer func() { _ = root.Close() }()
	if err := writeFile(root, caFile, cert); err != nil {
		return nil, err
	}
	h.d.Audit.SensitiveAction(r, id, "admin.cert.deploy", "success", certAudit{"origin_ca"})
	return httpapi.JSON(http.StatusOK, deployed{OK: true, Cert: readCert(root, caFile), RequiresRestart: true})
}

// removeFile 刪除一個檔案，已經不在時也算成功。Node 刪除失敗時仍回報成功，管理員會以為私鑰已經刪掉。
func (h handlers) removeFile(name string) error {
	root, err := h.folder(false)
	if err != nil || root == nil {
		return err
	}
	defer func() { _ = root.Close() }()
	if err := root.Remove(name); err != nil && !errors.Is(err, fs.ErrNotExist) {
		return err
	}
	return nil
}

type removed struct {
	OK              bool   `json:"ok"`
	Target          string `json:"target,omitzero"`
	RequiresRestart bool   `json:"requiresRestart"`
}

// deleteTarget 對應 resolveOriginCertDeleteTarget。預設只刪憑證，刪除私鑰必須另外確認。
func deleteTarget(target, confirm string) (string, error) {
	switch {
	case target == "" || target == "cert":
		return "cert", nil
	case target != "key":
		return "", badRequest("target 必須為 cert 或 key")
	case confirm != "DELETE_ORIGIN_KEY":
		return "", badRequest("刪除 Origin 私鑰需帶 confirm=DELETE_ORIGIN_KEY 確認參數")
	}
	return "key", nil
}

func (h handlers) deleteOrigin(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	q := r.URL.Query()
	target, err := deleteTarget(q.Get("target"), q.Get("confirm"))
	if err != nil {
		return nil, err
	}
	name, kind := certFile, "origin_cert"
	if target == "key" {
		name, kind = keyFile, "origin_key"
	}
	if err := h.removeFile(name); err != nil {
		return nil, err
	}
	h.d.Audit.SensitiveAction(r, id, "admin.cert.delete", "success", certAudit{kind})
	return httpapi.JSON(http.StatusOK, removed{true, target, true})
}

func (h handlers) deleteCA(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	if err := h.removeFile(caFile); err != nil {
		return nil, err
	}
	h.d.Audit.SensitiveAction(r, id, "admin.cert.delete", "success", certAudit{"origin_ca"})
	return httpapi.JSON(http.StatusOK, removed{OK: true, RequiresRestart: true})
}
