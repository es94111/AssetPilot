package httpapi

import (
	"bufio"
	"errors"
	"fmt"
	"io"
	"net"
	"net/http"
	"net/http/httptest"
	"os"
	"strings"
	"testing"
	"time"
)

// 收大檔案的端點可以放寬總期限，但停住不送的連線要更早結束，而且馬上收得到回應。
func TestAllowSlowUpload(t *testing.T) {
	original := bodyTimeout
	bodyTimeout = 300 * time.Millisecond
	t.Cleanup(func() { bodyTimeout = original })
	const idle, total = 500 * time.Millisecond, 1500 * time.Millisecond
	rt := NewRouter("all", http.NotFoundHandler())
	rt.API("test", "POST /api/database/import", func(r *http.Request) (*Response, error) {
		AllowSlowUpload(r, idle, total)
		_, err := io.Copy(io.Discard, r.Body)
		if errors.Is(err, os.ErrDeadlineExceeded) {
			return Bytes(http.StatusBadRequest, "text/plain", []byte("slow")), nil
		}
		return Bytes(http.StatusOK, "text/plain", []byte("done")), err
	})
	server := httptest.NewServer(rt)
	t.Cleanup(server.Close)
	for _, c := range []struct {
		name        string
		size, sent  int
		every       time.Duration
		want        string
		least, most time.Duration
	}{
		{"慢但持續送完", 9, 9, 100 * time.Millisecond, "done", 700 * time.Millisecond, 1400 * time.Millisecond},
		{"中途停住", 100, 2, 50 * time.Millisecond, "slow", 400 * time.Millisecond, 950 * time.Millisecond},
		{"一直送不完", 1000, 100, 50 * time.Millisecond, "slow", 1400 * time.Millisecond, 2400 * time.Millisecond},
	} {
		t.Run(c.name, func(t *testing.T) {
			t.Parallel()
			conn, err := net.Dial("tcp", strings.TrimPrefix(server.URL, "http://"))
			if err != nil {
				t.Fatal(err)
			}
			defer func() { _ = conn.Close() }()
			_ = conn.SetDeadline(time.Now().Add(10 * time.Second))
			start := time.Now()
			_, _ = fmt.Fprintf(conn, "POST /api/database/import HTTP/1.1\r\nHost: a\r\nConnection: close\r\nContent-Length: %d\r\n\r\n", c.size)
			go func() {
				for range c.sent {
					if _, err := conn.Write([]byte("x")); err != nil {
						return
					}
					time.Sleep(c.every)
				}
			}()
			got, _ := bufio.NewReader(conn).ReadString(0) // 讀到連線關閉
			if spent := time.Since(start); !strings.HasSuffix(got, c.want) || spent < c.least || spent > c.most {
				t.Errorf("%v 後得到 %q，應為 %s", spent, got, c.want)
			}
		})
	}
}
