package backup

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net"
	"net/http"
	"net/http/httptest"
	"strings"
	"sync"
	"testing"
	"time"

	"github.com/es94111/AssetPilot/server/internal/testdb"
)

func TestRestoreFormLimit(t *testing.T) {
	whole := upload(t, []byte("backup"), testPhrase)
	body, err := io.ReadAll(whole.Body)
	if err != nil {
		t.Fatal(err)
	}
	// 多一個不使用的欄位，檔案和密語都已經收完。
	prefix := string(body[:len(body)-4]) + "\r\nContent-Disposition: form-data; name=\"extra\"\r\n\r\n"
	for _, c := range []struct {
		body  string
		limit int64
		code  string
	}{
		{string(body), int64(len(body)), ""},
		{string(body) + "x", int64(len(body)), "too_large"},
		{prefix + strings.Repeat("x", 4096), int64(len(prefix)) + 10, "too_large"},
		{prefix + "cut", int64(len(prefix)) + 10, "incomplete_upload"},
	} {
		r := httptest.NewRequestWithContext(t.Context(), http.MethodPost, "/api/database/import", strings.NewReader(c.body))
		r.ContentLength = -1
		r.Header.Set("Content-Type", whole.Header.Get("Content-Type"))
		file, phrase, err := readRestoreLimited(r, c.limit)
		if c.code == "" {
			if err != nil || string(file) != "backup" || phrase != testPhrase {
				t.Errorf("剛好到上限應可讀取：%v", err)
			}
		} else if input, ok := errors.AsType[*InputError](err); !ok || input.Code != c.code || file != nil || phrase != "" {
			t.Errorf("應拒絕整份表單，預期 %s，得到 %v", c.code, err)
		}
	}
}

// sending 是用真正的連線上傳到一半的還原檔。
type sending struct {
	t testing.TB
	net.Conn
	rest []byte // 還沒送出的內容
}

// begin 送出標頭與前 sent 個位元組。
func begin(t testing.TB, base string, file []byte, sent int) *sending {
	t.Helper()
	r := upload(t, file, testPhrase)
	body, err := io.ReadAll(r.Body)
	if err != nil {
		t.Fatal(err)
	}
	conn, err := net.Dial("tcp", strings.TrimPrefix(base, "http://"))
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { _ = conn.Close() })
	_ = conn.SetDeadline(time.Now().Add(30 * time.Second))
	if _, err := fmt.Fprintf(conn, "POST /api/database/import HTTP/1.1\r\nHost: a\r\nX-Test-User: super\r\nContent-Type: %s\r\nContent-Length: %d\r\n\r\n%s",
		r.Header.Get("Content-Type"), len(body), body[:sent]); err != nil {
		t.Fatal(err)
	}
	return &sending{t, conn, body[sent:]}
}

func (s *sending) answer() (status int, got reply) {
	s.t.Helper()
	head, body, _ := strings.Cut(string(s.read()), "\r\n\r\n")
	_, _ = fmt.Sscanf(head, "HTTP/1.1 %d", &status)
	_ = json.Unmarshal([]byte(body), &got)
	return status, got
}

func (s *sending) read() []byte {
	b := make([]byte, 64<<10)
	n, err := s.Read(b)
	if err != nil {
		s.t.Error("收不到回應：", err)
	}
	return b[:n]
}

// locked 回答還原鎖是不是有人持有。
func (h *site) locked() bool {
	h.t.Helper()
	return testdb.One[int](h.t, h.s.d.Store, `SELECT count(*) FROM pg_locks WHERE locktype = 'advisory' AND database = (SELECT oid FROM pg_database WHERE datname = current_database())`) > 0
}

// 第一份還在上傳時，其他的馬上被拒絕，不會讀進記憶體。不能和其他測試同時執行。
func TestOnlyOneUploadInMemory(t *testing.T) {
	h := newSite(t, testdb.New(t), nil)
	db := h.s.d.Store
	prepareNote(t, db)
	small := []byte(dumpText(t, h.s, SQLOptions{}))
	server := httptest.NewServer(h)
	defer server.Close()
	first := begin(t, server.URL, small, 2000)
	waitFor(t, "第一份取得還原鎖", h.locked)

	const size = 40 << 20
	kind := `multipart/form-data; boundary=x`
	head := "--x\r\nContent-Disposition: form-data; name=\"file\"; filename=\"a.sql\"\r\n\r\n"
	junk := bytes.Repeat([]byte("x"), 64<<10)
	grown := peak(func() {
		var wg sync.WaitGroup
		for range 5 {
			wg.Go(func() {
				parts := []io.Reader{strings.NewReader(head)}
				for range size / len(junk) {
					parts = append(parts, bytes.NewReader(junk))
				}
				r, err := http.NewRequestWithContext(t.Context(), http.MethodPost, server.URL+"/api/database/import", io.MultiReader(parts...))
				if err != nil {
					t.Error(err)
					return
				}
				r.ContentLength = int64(len(head) + size)
				r.Header.Set("Content-Type", kind)
				r.Header.Set("X-Test-User", "super")
				res, err := http.DefaultClient.Do(r)
				if err != nil {
					t.Error(err)
					return
				}
				defer func() { _ = res.Body.Close() }()
				if b, _ := io.ReadAll(res.Body); res.StatusCode != 409 || !strings.Contains(string(b), RestoreInProgress) {
					t.Errorf("得到 %d %s", res.StatusCode, b)
				}
			})
		}
		wg.Wait()
	})
	t.Logf("5 份 %d MiB 的檔案，記憶體最多增加 %d MiB", size>>20, grown>>20)
	if grown > size/2 {
		t.Error("被拒絕的檔案讀進了記憶體")
	}
	// 格式一看就不對的，不必等鎖。
	want(t, "不是表單", h.json("super", "POST", "/api/database/import", phraseBody), 400, "invalid_request")

	testdb.Exec(t, db, "UPDATE fixture SET note = 'changed'")
	if _, err := first.Write(first.rest); err != nil {
		t.Fatal(err)
	}
	if status, got := first.answer(); status != 200 || !got.OK || h.note() != "original" {
		t.Errorf("第一份得到 %d %+v", status, got)
	}
	waitFor(t, "放開還原鎖", func() bool { return !h.locked() }) // 送出回應以後才放開
}

// 停住、太慢或中途斷線的上傳都要放開還原鎖，資料不變，下一份才能還原。
func TestStalledUploadReleasesLock(t *testing.T) {
	t.Parallel()
	for name, run := range map[string]func(h *site, s *sending){
		"停住": func(h *site, s *sending) {
			if status, got := s.answer(); status != 400 || got.Code != "incomplete_upload" || !strings.Contains(got.Error, "上傳太慢") {
				h.t.Errorf("得到 %d %+v", status, got)
			}
		},
		"一直很慢": func(h *site, s *sending) {
			start := time.Now()
			go func() {
				for i := range s.rest {
					if _, err := s.Write(s.rest[i : i+1]); err != nil {
						return
					}
					time.Sleep(50 * time.Millisecond)
				}
			}()
			if status, got := s.answer(); status != 400 || !strings.Contains(got.Error, "上傳太慢") {
				h.t.Errorf("得到 %d %+v", status, got)
			}
			if spent := time.Since(start); spent < time.Second || spent > 6*time.Second {
				h.t.Errorf("%v 才停止", spent)
			}
		},
		"斷線": func(_ *site, s *sending) { _ = s.Close() },
	} {
		t.Run(name, func(t *testing.T) {
			t.Parallel()
			h := newSite(t, testdb.New(t), nil)
			prepareNote(t, h.s.d.Store)
			file := []byte(dumpText(t, h.s, SQLOptions{}))
			testdb.Exec(t, h.s.d.Store, "UPDATE fixture SET note = 'current'")
			h.s.uploadIdle, h.s.uploadLimit = time.Second, 2*time.Second
			if name == "斷線" { // 不靠期限，斷線當下就要放開
				h.s.uploadIdle, h.s.uploadLimit = time.Hour, time.Hour
			}
			server := httptest.NewServer(h)
			t.Cleanup(server.Close)
			s := begin(t, server.URL, file, 2000)
			waitFor(t, "取得還原鎖", h.locked)
			run(h, s)
			waitFor(t, "放開還原鎖", func() bool { return !h.locked() })
			if h.note() != "current" || len(h.copies()) != 0 {
				t.Error("資料改變了，或留下副本")
			}
			want(t, "下一份", h.do(upload(t, file, testPhrase), "super"), 200, "")
		})
	}
}

// 上傳途中失去鎖時，別人已經可以開始還原，這一份要停止接收，不能繼續占用記憶體。
func TestUploadStopsWhenLockIsLost(t *testing.T) {
	t.Parallel()
	ctx, cancel := context.WithCancelCause(t.Context())
	r := upload(t, bytes.Repeat([]byte("x"), 1<<20), testPhrase)
	rest := r.Body
	r.Body = io.NopCloser(io.MultiReader(io.LimitReader(rest, 2000), readerFunc(func([]byte) (int, error) {
		cancel(errLockLost)
		return 0, io.EOF
	}), rest))
	s := newSite(t, testdb.New(t), nil).s
	if file, _, err := s.receive(ctx, r); file != nil || !errors.Is(err, errLockLost) {
		t.Errorf("得到 %d 位元組，%v", len(file), err)
	}
	if left, _ := io.Copy(io.Discard, rest); left < 900<<10 {
		t.Errorf("失去鎖之後仍然收完檔案，只剩 %d 位元組", left)
	}
}

type readerFunc func([]byte) (int, error)

func (f readerFunc) Read(p []byte) (int, error) { return f(p) }
