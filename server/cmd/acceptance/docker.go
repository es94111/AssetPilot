package main

import (
	"bytes"
	"cmp"
	"context"
	"crypto/rand"
	"encoding/hex"
	"errors"
	"fmt"
	"os"
	"os/exec"
	"regexp"
	"slices"
	"strings"
	"sync"
	"time"
)

// lab 是一個項目專用的網路、磁碟區與容器，結束後全部清掉。
type lab struct {
	options
	ctx   context.Context
	name  string
	index int

	id         string // 所有名稱的開頭
	public     bool   // 使用看起來像公開網址的範圍，程式才願意連到通知辨識服務的替身
	open       bool   // 只給演練使用：建立可以對外連線的網路
	private    bool   // 裡面是正式資料的副本，錯誤訊息不能帶出內容
	network    string
	password   string // 資料庫密碼
	mu         sync.Mutex
	containers []string
	volumes    []string
	files      []string
}

// failure 用 panic 傳遞，讓檢查的步驟可以一行一行寫下去。
type failure struct{ error }

func (l *lab) fail(format string, args ...any) { panic(failure{fmt.Errorf(format, args...)}) }

func (l *lab) must(err error, what string) {
	if err != nil {
		l.fail("%s：%w", what, err)
	}
}

func (l *lab) check(ok bool, format string, args ...any) {
	if !ok {
		l.fail(format, args...)
	}
}

var printing sync.Mutex

func (l *lab) say(format string, args ...any) {
	printing.Lock()
	defer printing.Unlock()
	fmt.Printf("%s [%s] %s\n", time.Now().Format("15:04:05"), l.name, fmt.Sprintf(format, args...))
}

func random(n int) string {
	b := make([]byte, n)
	_, _ = rand.Read(b)
	return hex.EncodeToString(b)
}

func (l *lab) do(run func(*lab)) (err error) {
	l.id, l.password = cmp.Or(l.id, "assetpilot-smoke-"+random(4)), random(12)
	defer func() {
		if r := recover(); r != nil {
			f, ok := r.(failure)
			if !ok {
				panic(r)
			}
			err = f.error
			l.dump()
		}
		if err == nil || !l.keep {
			l.clean()
		}
	}()
	l.createNetwork()
	run(l)
	return nil
}

// createNetwork 建立不能對外連線的網路。網址用保留給文件的範圍，
// 因為程式不允許照片的 S3 端點解析到內部位址。
func (l *lab) createNetwork() {
	l.network = l.id
	var err error
	for try := range 48 {
		at := (l.index*7 + try) % 48
		base := []string{"192.0.2", "198.51.100", "203.0.113"}[at%3]
		subnet := fmt.Sprintf("%s.%d/28", base, at/3*16)
		if l.public {
			subnet = fmt.Sprintf("203.0.114.%d/28", try%16*16)
		}
		args := []string{"network", "create", "--internal", "--subnet", subnet, l.network}
		if l.open {
			args = slices.Delete(args, 2, 3)
		}
		if _, err = l.try(args...); err == nil {
			return
		}
	}
	l.fail("無法建立網路：%w", err)
}

// clean 不使用已經取消的 ctx，按下 Ctrl+C 也會清乾淨。
func (l *lab) clean() {
	ctx, cancel := context.WithTimeout(context.WithoutCancel(l.ctx), time.Minute)
	defer cancel()
	run := func(args ...string) { _ = exec.CommandContext(ctx, "docker", args...).Run() }
	if len(l.containers) > 0 {
		run(append([]string{"rm", "--force", "--volumes"}, l.containers...)...)
	}
	if len(l.volumes) > 0 {
		run(append([]string{"volume", "rm", "--force"}, l.volumes...)...)
	}
	run("network", "rm", l.network)
	for _, file := range l.files {
		_ = os.RemoveAll(file)
	}
}

// dump 在失敗時印出應用程式最後的紀錄。
func (l *lab) dump() {
	if l.private {
		return
	}
	for _, name := range l.containers {
		if strings.Contains(name, "-app") {
			out, _ := exec.Command("docker", "logs", "--tail", "40", name).CombinedOutput()
			l.say("%s 的紀錄：\n%s", name, out)
		}
	}
}

// try 執行 docker 並回傳標準輸出。
func (l *lab) try(args ...string) (string, error) {
	cmd := exec.CommandContext(l.ctx, "docker", args...)
	var out, errs bytes.Buffer
	cmd.Stdout, cmd.Stderr = &out, &errs
	if err := cmd.Run(); err != nil {
		return out.String(), fmt.Errorf("docker %s：%w\n%s", args[0], err, l.visible(errs.String()))
	}
	return strings.TrimSpace(out.String()), nil
}

// visible 是可以印出來的錯誤訊息。資料庫的錯誤可能引用整列資料，副本只留下錯誤代碼。
func (l *lab) visible(text string) string {
	if !l.private {
		return strings.TrimSpace(text)
	}
	return strings.Join(slices.Compact(errorCode.FindAllString(text, 5)), "、")
}

// errorCode 是 psql 在 VERBOSITY=sqlstate 時的錯誤，以及 Docker 自己的錯誤。
var errorCode = regexp.MustCompile(`(ERROR|FATAL): +[0-9A-Z]{5}|No such (container|image|network|volume)|Conflict|permission denied|no space left on device|Unable to find image`)

func (l *lab) docker(args ...string) string {
	out, err := l.try(args...)
	l.must(err, "執行失敗")
	return out
}

func (l *lab) volume(name string) string {
	name = l.id + "-" + name
	l.docker("volume", "create", name)
	l.mu.Lock()
	defer l.mu.Unlock()
	l.volumes = append(l.volumes, name)
	return name
}

func (l *lab) tempDir() string {
	dir, err := os.MkdirTemp("", l.id+"-*")
	l.must(err, "建立暫存資料夾")
	l.files = append(l.files, dir)
	return dir
}

// container 是一個執行中的容器。
type container struct {
	l        *lab
	name, ip string
}

// run 啟動容器。args 是映像之前的參數，command 是映像之後的參數。
func (l *lab) run(name, image string, args []string, command ...string) *container {
	c := &container{l: l, name: l.id + "-" + name}
	l.mu.Lock()
	if !slices.Contains(l.containers, c.name) {
		l.containers = append(l.containers, c.name)
	}
	l.mu.Unlock()
	full := append([]string{"run", "--detach", "--name", c.name, "--network", l.network}, args...)
	l.docker(append(append(full, image), command...)...)
	c.refresh()
	return c
}

// refresh 重新讀取 IP，容器重新啟動後可能會變。
func (c *container) refresh() {
	c.ip = c.inspect("{{range .NetworkSettings.Networks}}{{.IPAddress}}{{end}}")
}

func (c *container) inspect(format string) string {
	return c.l.docker("container", "inspect", "--format", format, c.name)
}

func (c *container) running() bool { return c.inspect("{{.State.Running}}") == "true" }

func (c *container) exec(args ...string) string {
	return c.l.docker(append([]string{"exec", c.name}, args...)...)
}

func (c *container) logs() string {
	out, err := exec.CommandContext(c.l.ctx, "docker", "logs", c.name).CombinedOutput()
	c.l.must(err, "讀取紀錄")
	return string(out)
}

func (c *container) start() {
	c.l.docker("start", c.name)
	c.refresh()
}

// stop 用 docker stop 停止，回傳花費的時間與結束代碼。
func (c *container) stop() (time.Duration, string) {
	start := time.Now()
	c.l.docker("stop", "--time", "30", c.name)
	return time.Since(start), c.inspect("{{.State.ExitCode}}")
}

func (c *container) kill() { c.l.docker("kill", c.name) }

func (c *container) remove() { c.l.docker("rm", "--force", c.name) }

// processes 回傳容器裡每個程序的完整命令列。
func (c *container) processes() string {
	return c.l.docker("top", c.name, "-eo", "pid,args")
}

// eventually 每 100 毫秒檢查一次，直到 ok 回傳 true。
func (l *lab) eventually(limit time.Duration, what string, ok func() bool) {
	for deadline := time.Now().Add(limit); !ok(); {
		if l.ctx.Err() != nil {
			l.fail("已中斷")
		}
		if time.Now().After(deadline) {
			l.fail("等了 %s 仍沒有完成：%s", limit, what)
		}
		time.Sleep(100 * time.Millisecond)
	}
}

// database 是測試用的 PostgreSQL。
type database struct {
	*container
	alias string
}

func (l *lab) postgres(alias, image string) *database {
	c := l.run(alias, image, []string{
		"--network-alias", alias, "--env", "POSTGRES_DB=assetpilot", "--env", "POSTGRES_USER=assetpilot", "--env", "POSTGRES_PASSWORD=" + l.password,
	})
	db := &database{c, alias}
	db.wait()
	return db
}

func (db *database) wait() {
	db.l.eventually(time.Minute, "資料庫啟動", func() bool {
		_, err := db.l.try("exec", db.name, "psql", "-X", "-h", "127.0.0.1", "-U", "assetpilot", "-d", "assetpilot", "-c", "SELECT 1")
		return err == nil
	})
}

func (db *database) url(name string) string {
	return "postgresql://assetpilot:" + db.l.password + "@" + db.alias + ":5432/" + name
}

func (db *database) query(name, sql string) string {
	return db.exec("psql", "-X", "-v", "ON_ERROR_STOP=1", "-v", "VERBOSITY="+db.l.verbosity(), "-U", "assetpilot", "-d", name, "-Atc", sql)
}

func (l *lab) verbosity() string {
	if l.private {
		return "sqlstate"
	}
	return "default"
}

// contents 回傳每張資料表的筆數與內容摘要。
func (db *database) contents(name string) map[string]string {
	return db.contentsOf(name, db.columns(name))
}

// columns 回傳每張資料表現在的欄位。升級會加上新的欄位，用升級前的欄位比對，才看得出原本的內容有沒有變。
func (db *database) columns(name string) map[string]string {
	out := map[string]string{}
	for line := range strings.Lines(db.query(name, `SELECT c.table_name || '=' || string_agg(quote_ident(c.column_name), ',' ORDER BY c.ordinal_position)
		FROM information_schema.columns c JOIN pg_tables t ON t.schemaname = c.table_schema AND t.tablename = c.table_name WHERE c.table_schema = 'public' GROUP BY c.table_name`)) {
		table, columns, _ := strings.Cut(strings.TrimSpace(line), "=")
		out[table] = columns
	}
	if len(out) == 0 {
		db.l.must(errors.New("沒有任何資料表"), "讀取 "+name)
	}
	return out
}

func (db *database) contentsOf(name string, columns map[string]string) map[string]string {
	var parts []string
	for table, names := range columns {
		parts = append(parts, fmt.Sprintf(`SELECT '%[1]s=' || count(*) || ' ' || md5(coalesce(string_agg(x::text, E'\n' ORDER BY x::text COLLATE "C"), '')) FROM (SELECT %[2]s FROM public.%[1]s) x`, table, names))
	}
	out := map[string]string{}
	for line := range strings.Lines(db.query(name, strings.Join(parts, " UNION ALL "))) {
		table, sum, _ := strings.Cut(strings.TrimSpace(line), "=")
		out[table] = sum
	}
	return out
}

// same 比對兩份內容，ignore 是允許不同的資料表。回傳比對的資料表與總筆數。
func (l *lab) same(what string, got, want map[string]string, ignore ...string) (tables, rows int) {
	var different []string
	for table, sum := range want {
		if slices.Contains(ignore, table) {
			continue
		}
		if got[table] != sum {
			different = append(different, fmt.Sprintf("%s：得到 %q，應為 %q", table, got[table], sum))
		}
		var n int
		_, _ = fmt.Sscan(sum, &n)
		tables, rows = tables+1, rows+n
	}
	slices.Sort(different)
	l.check(len(different) == 0, "%s的內容不同：\n%s", what, strings.Join(different, "\n"))
	return tables, rows
}
