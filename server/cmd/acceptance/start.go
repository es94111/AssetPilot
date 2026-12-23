package main

import (
	"bufio"
	"encoding/json"
	"fmt"
	"io"
	"net"
	"net/http"
	"strings"
	"time"
)

// hardened 是建議的安全設定：唯讀的檔案系統、沒有任何特殊權限。只有 /tmp、資料與照片可以寫入。
func (l *lab) hardened(data, uploads string) []string {
	return []string{
		"--read-only", "--tmpfs", "/tmp", "--cap-drop", "ALL", "--security-opt", "no-new-privileges",
		"--volume", data + ":/app/data", "--volume", uploads + ":/app/uploads",
	}
}

func checkStart(l *lab) {
	db := l.postgres("postgres", postgres17)
	a := l.startApp("app", l.image, db, l.hardened(l.volume("data"), l.volume("uploads"))...)
	healthy := a.waitHealthy(time.Minute)
	started := time.Now()
	key := a.setup()
	l.say("空的資料庫：%.2f 秒開始回應，再 %.2f 秒建好資料表並完成首次設定", healthy.Seconds(), time.Since(started).Seconds())
	a.login(key)
	tx := a.addTransaction("首次啟動新增的交易")
	picture := photo(1000)
	path := a.upload(tx, picture)
	a.checkPhoto(path, picture)
	l.eventually(time.Minute, "Docker 的健康檢查通過", func() bool { return a.inspect("{{.State.Health.Status}}") == "healthy" })
	l.say("唯讀環境下完成首次設定、登入、記帳與照片（%d KB），閒置記憶體 %s", len(picture)>>10, a.memory())

	a.checkDatabaseOutage()
	a.checkGracefulStop()

	a.start()
	restarted := a.waitHealthy(time.Minute)
	a.waitReady(time.Minute)
	a.checkPhoto(path, picture) // 重新啟動前的登入仍然有效
	a.login(key)
	l.check(a.hasTransaction("首次啟動新增的交易") && a.hasTransaction("停止時還在送出的交易"), "重新啟動後交易不見了")
	l.say("既有的資料庫：%.2f 秒開始回應，登入狀態、交易與照片都在，閒置記憶體 %s", restarted.Seconds(), a.memory())
	logs := a.logs()
	l.check(!strings.Contains(logs, l.password), "紀錄裡出現資料庫密碼")
	for line := range strings.Lines(logs) { // 資料庫離線只記警告
		l.check(!strings.Contains(line, `"level":"ERROR"`), "紀錄裡有非預期的錯誤：%s", line)
	}
}

// checkDatabaseOutage 確認資料庫離線時容器仍算健康、不會重新啟動，恢復後自動可用。
func (a *app) checkDatabaseOutage() {
	l := a.l
	before := a.inspect("{{.State.StartedAt}} {{.RestartCount}}")
	a.db.stop()
	l.eventually(20*time.Second, "資料庫離線時回 503", func() bool { return a.status("/api/accounts") == http.StatusServiceUnavailable })
	l.check(a.status("/api/health") == 200, "資料庫離線時 /api/health 應該維持 200")
	a.exec("/usr/local/bin/assetpilot", "healthcheck")
	a.db.start()
	a.db.wait()
	start := time.Now()
	l.eventually(30*time.Second, "資料庫恢復後可以使用", func() bool { return a.status("/api/accounts") == 200 })
	l.check(a.inspect("{{.State.StartedAt}} {{.RestartCount}}") == before, "資料庫離線期間容器重新啟動了")
	l.say("資料庫離線：需要登入的功能回 503，健康檢查維持正常，恢復後 %.1f 秒內可用，沒有重新啟動", time.Since(start).Seconds())
}

// checkGracefulStop 在請求只送出一半時停止容器，確認這個請求仍會做完。
func (a *app) checkGracefulStop() {
	l := a.l
	body, err := json.Marshal(newTransaction("停止時還在送出的交易"))
	l.must(err, "產生請求")
	conn, err := net.Dial("tcp", a.ip+":3000")
	l.must(err, "連線")
	defer func() { _ = conn.Close() }()
	_, err = fmt.Fprintf(conn, "POST /api/transactions HTTP/1.1\r\nHost: localhost:3000\r\nOrigin: %s\r\nCookie: %s\r\nContent-Type: application/json\r\nContent-Length: %d\r\n\r\n%s",
		origin, a.cookie, len(body), body[:len(body)/2])
	l.must(err, "送出前半")
	time.Sleep(500 * time.Millisecond) // 讓伺服器開始處理

	type stopped struct {
		took time.Duration
		code string
		err  error
	}
	done := make(chan stopped, 1)
	go func() {
		start := time.Now()
		_, err := l.try("stop", "--time", "30", a.name)
		done <- stopped{took: time.Since(start), err: err}
	}()
	l.eventually(10*time.Second, "停止接受新請求", func() bool {
		c, err := net.DialTimeout("tcp", a.ip+":3000", time.Second)
		if err == nil {
			_ = c.Close()
		}
		return err != nil
	})
	time.Sleep(2 * time.Second)
	_, err = conn.Write(body[len(body)/2:])
	l.must(err, "送出後半")
	resp, err := http.ReadResponse(bufio.NewReader(conn), nil)
	l.must(err, "停止期間的請求沒有收到回應")
	content, err := io.ReadAll(resp.Body)
	l.must(err, "停止期間的回應不完整")
	_ = resp.Body.Close()
	l.check(resp.StatusCode == 201, "停止期間的請求得到 %d %s", resp.StatusCode, content)
	s := <-done
	l.must(s.err, "停止容器")
	s.code = a.inspect("{{.State.ExitCode}}")
	l.check(s.took < 30*time.Second && s.code == "0", "停止花了 %s，結束代碼 %s", s.took, s.code)
	l.say("停止：進行中的請求做完並回 201，%.1f 秒結束，結束代碼 0", s.took.Seconds())
}
