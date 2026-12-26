package userdata_test

import (
	"bufio"
	"fmt"
	"net"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"github.com/es94111/AssetPilot/server/internal/testapp"
	"github.com/es94111/AssetPilot/server/internal/testdb"
	"github.com/es94111/AssetPilot/server/internal/userdata"
)

// 手機網路很慢時，資料包要能慢慢傳完；停住不傳的要結束並說明原因，沒有做成的都要留下紀錄，App 才查得到。
func TestSlowBundleUpload(t *testing.T) {
	const idle = time.Second
	s := testdb.New(t)
	testapp.User(t, s, "u", "")
	a := testapp.New(t, s, testapp.Options{})
	file := a.Do("u", "GET", bundlePath, nil).Body.Bytes()
	userdata.SetUploadLimits(t, a.Deps, idle, 3*idle)
	server := httptest.NewServer(a.Handler)
	t.Cleanup(server.Close)

	send := func(t *testing.T, size int, chunks [][]byte, every time.Duration, hangUp bool) (string, time.Duration) {
		conn, err := net.Dial("tcp", strings.TrimPrefix(server.URL, "http://"))
		if err != nil {
			t.Fatal(err)
		}
		defer func() { _ = conn.Close() }()
		_ = conn.SetDeadline(time.Now().Add(20 * time.Second))
		head := a.Request("u", "POST", bundlePath, nil)
		var b strings.Builder
		_ = head.Header.Write(&b)
		started := time.Now()
		_, _ = fmt.Fprintf(conn, "POST %s HTTP/1.1\r\nHost: %s\r\nConnection: close\r\nContent-Length: %d\r\n%s\r\n", bundlePath, head.Host, size, b.String())
		go func() {
			for _, chunk := range chunks {
				if _, err := conn.Write(chunk); err != nil {
					return
				}
				time.Sleep(every)
			}
			if hangUp {
				_ = conn.Close()
			}
		}()
		got, _ := bufio.NewReader(conn).ReadString(0)
		return got, time.Since(started)
	}
	records := func() string {
		return testdb.One[string](t, s, `SELECT COALESCE(string_agg(result || ' ' || COALESCE(metadata::jsonb->>'failure_reason', ''), ', ' ORDER BY timestamp), '') FROM data_operation_audit_log WHERE action = 'restore_data_bundle'`)
	}

	half := len(file) / 2
	if got, spent := send(t, len(file), [][]byte{file[:half], file[half : half+9], file[half+9:]}, idle*6/10, false); !strings.Contains(got, " 200 OK") || spent < idle {
		t.Errorf("慢慢傳完應該成功，%v 後得到 %q", spent, got)
	}
	got, spent := send(t, len(file), [][]byte{file[:half]}, 0, false)
	if !strings.Contains(got, " 400 ") || !strings.Contains(got, "上傳太慢，所以停止了") || spent < idle || spent > 2*idle+idle/2 {
		t.Errorf("停住不傳，%v 後得到 %q", spent, got)
	}
	send(t, len(file), [][]byte{file[:half]}, 0, true)
	const want = "success , failed incomplete_upload, failed incomplete_upload"
	for range 50 {
		if records() == want {
			break
		}
		time.Sleep(100 * time.Millisecond)
	}
	if got := records(); got != want {
		t.Errorf("紀錄是 %q，應為 %q", got, want)
	}
}
