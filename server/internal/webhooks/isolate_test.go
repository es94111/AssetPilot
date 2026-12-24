package webhooks

import (
	"crypto/ecdsa"
	"crypto/elliptic"
	"crypto/rand"
	"crypto/tls"
	"crypto/x509"
	"math/big"
	"net/http"
	"net/http/httptest"
	"testing"
	"time"

	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// evilCertificate 是自己簽的憑證，網域名稱裡有一個空字元。任何人都做得出來。
func evilCertificate(t *testing.T) *tls.Certificate {
	t.Helper()
	key, err := ecdsa.GenerateKey(elliptic.P256(), rand.Reader)
	if err != nil {
		t.Fatal(err)
	}
	template := &x509.Certificate{SerialNumber: big.NewInt(1), NotBefore: time.Now().Add(-time.Hour), NotAfter: time.Now().Add(time.Hour), DNSNames: []string{"a\x00b.example"}}
	der, err := x509.CreateCertificate(rand.Reader, template, template, &key.PublicKey, key)
	if err != nil {
		t.Fatal(err)
	}
	return &tls.Certificate{Certificate: [][]byte{der}, PrivateKey: key}
}

// 一個人的接收端回什麼內容，都只能讓他自己的事件失敗：結果要寫得進資料庫，試滿 5 次就停，
// 其他人的事件在同一次觸發就要送完。TLS 的錯誤文字會帶出對方憑證上的名稱，含空字元時存不進 PostgreSQL。
func TestBadCertificateDoesNotStopEveryone(t *testing.T) {
	db, r := newDB(t), &recorder{}
	f := setup(t, db, nil)
	evil := evilCertificate(t)
	server := httptest.NewUnstartedServer(http.HandlerFunc(func(_ http.ResponseWriter, req *http.Request) { r.add(req) }))
	server.TLS = &tls.Config{MinVersion: tls.VersionTLS12, GetCertificate: func(h *tls.ClientHelloInfo) (*tls.Certificate, error) {
		if h.ServerName == "evil.example" {
			return evil, nil
		}
		return nil, nil
	}}
	server.StartTLS()
	t.Cleanup(server.Close)
	f.net.https, f.net.hosts["evil.example"] = server, []string{publicIPv4}

	if _, _, err := f.create(t.Context(), always, "u1", "https://evil.example/", []any{"transaction.updated"}); err != nil {
		t.Fatal(err)
	}
	f.subscribe("u2", "transaction.updated")
	f.emitMany("u1", 1)
	f.ms.Add(1)
	f.emitMany("u2", 3)
	for range 6 {
		f.TriggerDelivery()
		f.d.Tasks.Wait()
		f.ms.Add(2 * time.Hour.Milliseconds())
	}
	waiting := testdb.One[int](t, db, "SELECT count(*) FROM webhook_deliveries WHERE user_id = 'u2' AND status = 'pending'")
	bad := f.stored("user_id = 'u1'")
	t.Logf("壞掉的接收端：狀態 %s，嘗試 %d 次，錯誤 %q", bad.Status, bad.Attempts, bad.Error)
	if waiting != 0 {
		t.Errorf("觸發 6 次之後，另一個人的 3 個事件還有 %d 個沒有送", waiting)
	}
	if bad.Status != "failed" || bad.Attempts != maxAttempts {
		t.Errorf("壞掉的接收端應該試滿 %d 次就停，現在是 %s、%d 次", maxAttempts, bad.Status, bad.Attempts)
	}
}

// 一筆結果寫不進去時，只跳過那個訂閱，其他人照常送完。
func TestUnsavableResultDoesNotStopEveryone(t *testing.T) {
	db, r := newDB(t), &recorder{}
	f := setup(t, db, func(_ http.ResponseWriter, req *http.Request) { r.add(req) })
	f.subscribe("u1", "transaction.updated")
	f.subscribe("u2", "transaction.updated")
	f.emitMany("u1", 3)
	f.ms.Add(1)
	f.emitMany("u2", 7)
	testdb.Exec(t, db, "ALTER TABLE webhook_deliveries ADD CHECK (user_id <> 'u1' OR status <> 'success')")
	f.TriggerDelivery()
	f.d.Tasks.Wait()
	if n := testdb.One[int](t, db, "SELECT count(*) FROM webhook_deliveries WHERE user_id = 'u2' AND status = 'success'"); n != 7 || len(r.seen) != 8 {
		t.Errorf("另一個人的 7 個事件送出 %d 個，共連線 %d 次", n, len(r.seen))
	}
}

// 對方已經收到，但結果一直寫不進資料庫時，同一個事件最多送 maxAttempts 次。
func TestUnsavableResultStopsEventually(t *testing.T) {
	db, r := newDB(t), &recorder{}
	f := setup(t, db, func(_ http.ResponseWriter, req *http.Request) { r.add(req) })
	f.subscribe("u1", "transaction.updated")
	f.emitMany("u1", 1)
	testdb.Exec(t, db, "ALTER TABLE webhook_deliveries ADD CHECK (status <> 'success')")
	for range 3 * maxAttempts {
		f.TriggerDelivery()
		f.d.Tasks.Wait()
		f.ms.Add(2 * time.Hour.Milliseconds())
	}
	if got := f.stored("user_id = 'u1'"); len(r.seen) != maxAttempts || got.Status != "failed" {
		t.Errorf("同一個事件送了 %d 次，狀態 %s，應為 %d 次後停止", len(r.seen), got.Status, maxAttempts)
	}
}
