package main

import (
	"cmp"
	"context"
	"flag"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"slices"
	"strings"
	"time"

	"github.com/es94111/AssetPilot/server/internal/config"
	"github.com/es94111/AssetPilot/server/internal/store"
)

// 正式資料副本的驗收（計畫書 9.10）。
//
//	go run ./cmd/acceptance copy -image <v7> -backup <備份檔> -keys <.env> [-passphrase-file <檔案>] [-photos <資料夾>]
//
// 流程：
//
//	備份檔 ─還原─▶ 資料庫 ─v6 升級─▶ 關掉自動工作、放入替身登入 ─複製─┬─▶ v6 讀取 ─┐
//	                                                              └─▶ v7 讀取 ─┴─▶ 逐人逐欄比較 ─▶ 報告
//
// 所有容器都在不能對外連線的網路，資料庫放在記憶體，結束後全部刪除。
// 報告與畫面只有使用者編號、欄位名稱與金額。

const copyPrefix = "assetpilot-copy-"

type copyOptions struct {
	backup, keys, passphraseFile, photos string
	fixed                                string // 已套用已知修正的 Node 映像
	oldErrors                            string // 找出舊規則寫錯的紀錄的 SQL
	major                                string
	out                                  string
	hideAmounts                          bool
	months                               int
	fault                                string // 以下兩項只給演練使用
	secretsOnly                          bool
}

// copyRun 是一次驗收。
type copyRun struct {
	*lab
	copyOptions
	report *report

	pg         *database
	pgImage    string
	values     map[string]string // 金鑰設定檔的全部內容
	named      []string          // 正式環境有設定、但只知道名稱的變數
	env        config.Env        // 隔離環境實際使用的設定
	origin     string            // 使用者平常開啟的網址
	backupKind string
	snapshot   *manifest // 輸入是 Restic 快照時才有
	stores     map[string]*store.Store
	people     []*person
	old, new   *site // v6 與 v7
	ref        *site // 已套用已知修正的 Node，沒有提供時是 nil
	replaced   map[string][]standIn
	base       map[string]map[string]string // 比較以前每張資料表的內容摘要
}

// 三個資料庫。v7 與 ref 都由 v6 升級完成的那一份複製，起點完全相同。
const (
	dbOld = "assetpilot"
	dbNew = "assetpilot_v7"
	dbRef = "assetpilot_ref"
)

func copyMain(args []string) int {
	set := flag.NewFlagSet("copy", flag.ExitOnError)
	o, c := options{}, copyOptions{}
	copyFlags(set, &o, &c)
	clean := set.Bool("clean", false, "只清除先前中斷時留下的副本、容器與網路")
	_ = set.Parse(args)
	ctx, stop := interruptible()
	defer stop()
	if *clean {
		return exitCode(removeLeftovers(ctx))
	}
	if o.image == "" || c.backup == "" || c.keys == "" || set.NArg() > 0 {
		set.Usage()
		return 2
	}
	r, err := runCopy(ctx, o, c)
	if err != nil {
		fmt.Fprintln(os.Stderr, "驗收沒有完成：", err)
	}
	if r == nil {
		return 1
	}
	text := r.text(err)
	fmt.Println("\n" + text)
	if c.out != "" {
		// 含有金額，只給自己讀。
		if err := os.WriteFile(c.out, []byte(text), 0o600); err != nil {
			fmt.Fprintln(os.Stderr, "無法寫入報告：", err)
			return 1
		}
	}
	if err != nil || r.failed() {
		return 1
	}
	return 0
}

func exitCode(err error) int {
	if err != nil {
		fmt.Fprintln(os.Stderr, err)
		return 1
	}
	return 0
}

func copyFlags(set *flag.FlagSet, o *options, c *copyOptions) {
	set.StringVar(&o.image, "image", "", "要驗收的 v7 映像")
	set.StringVar(&o.platform, "platform", "linux/amd64", "v7 映像的架構")
	set.StringVar(&o.v6, "v6", v6Image, "正式環境目前使用的 v6 映像")
	set.StringVar(&c.backup, "backup", "", ".apb、pg_dump 檔，或 restic restore 還原出來的資料夾")
	set.StringVar(&c.keys, "keys", "", "金鑰設定檔，每行一個 名稱=值")
	set.StringVar(&c.passphraseFile, "passphrase-file", "", "只有一行備份密語的檔案，.apb 才需要")
	set.StringVar(&c.photos, "photos", "", "本機照片的資料夾，也就是 uploads/transaction-photos 的副本。沒有提供時只檢查照片金鑰")
	set.StringVar(&c.fixed, "v6-fixed", "", "已套用金額修正的 Node 映像。v7 和它相同的差異會列為「已知的修正」")
	set.StringVar(&c.oldErrors, "old-errors", "", "find-old-errors.sql 的位置。只統計舊規則可能寫錯的紀錄有幾筆")
	set.StringVar(&c.major, "postgres", "", "資料庫主版本 17 或 19，預設由備份檔判斷")
	set.StringVar(&c.out, "out", "", "報告要另外存成哪個檔案")
	set.BoolVar(&c.hideAmounts, "hide-amounts", false, "報告不顯示金額")
	set.IntVar(&c.months, "months", 24, "比較最近幾個月")
}

func runCopy(ctx context.Context, o options, c copyOptions) (*report, error) {
	l := &lab{ctx: ctx, options: o, name: "copy", private: true, id: copyPrefix + random(4), open: c.fault == "open-network"}
	r := &copyRun{lab: l, copyOptions: c, report: newReport(c.hideAmounts), stores: map[string]*store.Store{}, replaced: map[string][]standIn{}}
	err := l.do(func(*lab) {
		defer r.close()
		r.run()
	})
	if left := leftovers(context.WithoutCancel(ctx), l.id); left != "" {
		r.report.problem("清除", "還有沒刪除的東西，請執行 copy -clean："+left)
	} else {
		r.report.pass("清除", "副本、容器、磁碟區與網路都已刪除")
	}
	return r.report, err
}

func (r *copyRun) close() {
	for _, s := range r.stores {
		s.Pool.Close()
	}
}

// step 印出進度。內容只能是固定文字與數量。
func (r *copyRun) step(format string, args ...any) { r.say(format, args...) }

func (r *copyRun) run() {
	started := time.Now()
	r.step("讀取金鑰設定與備份檔")
	r.readKeys()
	r.checkIsolation()
	r.restoreBackup()
	r.checkRootKey()
	r.step("由 v6 升級到最後的結構")
	r.upgrade()
	r.people = r.loadPeople()
	r.checkSignIn()
	r.checkPhotoStorage()
	r.countOldErrors()
	r.step("放入測試用的登入與權杖")
	r.issueStandIns()
	r.step("啟動 v6 與 v7")
	r.startSites()
	r.step("檢查加密資料")
	r.checkSecrets()
	if r.secretsOnly {
		r.report.partial = true
		return
	}
	r.step("逐人比較 %d 位使用者", len(r.people))
	r.comparePeople()
	r.step("檢查既有的登入、API Token 與 MCP 憑證")
	r.checkStandIns()
	r.checkQuiet()
	r.step("v7 完整備份與還原")
	r.checkRoundTrip()
	r.step("換回 v6，再換回 v7")
	r.checkSwitch()
	r.report.duration = time.Since(started)
}

// db 連到其中一個副本。
func (r *copyRun) db(name string) *store.Store {
	if s := r.stores[name]; s != nil {
		return s
	}
	url := "postgresql://assetpilot:" + r.password + "@" + r.pg.ip + ":5432/" + name
	s, err := store.OpenTimeout(r.ctx, url, 4, 30*time.Second)
	r.must(err, "連到副本")
	r.stores[name] = s
	return s
}

// drop 關閉工具自己的連線，複製或刪除資料庫以前要先呼叫。
func (r *copyRun) drop(name string) {
	if s := r.stores[name]; s != nil {
		s.Pool.Close()
		delete(r.stores, name)
	}
}

// leftovers 列出名稱以 prefix 開頭的容器、磁碟區與網路。
func leftovers(ctx context.Context, prefix string) string {
	var found []string
	for _, kind := range [][]string{{"ps", "--all", "--format", "{{.Names}}"}, {"volume", "ls", "--format", "{{.Name}}"}, {"network", "ls", "--format", "{{.Name}}"}} {
		out, _ := exec.CommandContext(ctx, "docker", append(kind, "--filter", "name="+prefix)...).Output()
		found = append(found, strings.Fields(string(out))...)
	}
	return strings.Join(found, " ")
}

// removeLeftovers 清掉電腦中途關機時留下的副本。只刪除這個工具命名的東西。
func removeLeftovers(ctx context.Context) error {
	for _, kind := range [][]string{{"ps", "--all", "--format", "{{.Names}}"}, {"volume", "ls", "--format", "{{.Name}}"}, {"network", "ls", "--format", "{{.Name}}"}} {
		out, err := exec.CommandContext(ctx, "docker", append(kind, "--filter", "name="+copyPrefix)...).Output()
		if err != nil {
			return fmt.Errorf("docker %s：%w", kind[0], err)
		}
		names := slices.DeleteFunc(strings.Fields(string(out)), func(n string) bool { return !strings.HasPrefix(n, copyPrefix) })
		if len(names) == 0 {
			continue
		}
		remove := map[string][]string{"ps": {"rm", "--force", "--volumes"}, "volume": {"volume", "rm", "--force"}, "network": {"network", "rm"}}[kind[0]]
		if err := exec.CommandContext(ctx, "docker", append(remove, names...)...).Run(); err != nil {
			return fmt.Errorf("無法刪除 %s：%w", strings.Join(names, " "), err)
		}
		fmt.Println("已刪除", strings.Join(names, " "))
	}
	folders, _ := filepath.Glob(filepath.Join(os.TempDir(), copyPrefix+"*"))
	for _, folder := range folders {
		if err := os.RemoveAll(folder); err != nil {
			return err
		}
	}
	return nil
}

func (r *copyRun) postgresImage() string {
	return map[string]string{"17": postgres17, "19": postgres19}[cmp.Or(r.major, "17")]
}
