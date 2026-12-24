// Command acceptance 在容器外檢查 AssetPilot 的映像，只看對外的行為：HTTP、結束代碼、紀錄、檔案與資料庫內容。
// 不依賴映像裡有 Node 或 shell。需要 Docker，並且能直接連到容器的 IP（原生的 Linux 都可以）。
//
//	go run ./cmd/acceptance -image <映像> [-platform linux/amd64] [-v6 <v6 映像>] [-run image,start,...]
//
// 所有容器都接在不能對外連線的網路，不會連到真正的外部服務。結束後會清掉自己建立的東西。
package main

import (
	"context"
	"flag"
	"fmt"
	"os"
	"os/signal"
	"slices"
	"strings"
	"sync"
	"syscall"
	"time"
)

// 測試用到的映像都固定 digest。
const (
	postgres17 = "postgres:17-alpine@sha256:f9cf3e1f0066f0eb0c48707d864f0ac5941e9ff454a072077d97a4d278d07d73"
	postgres19 = "postgres:19.0-alpine3.24@sha256:10a21b9b9a2c810d9624be139ccf1cb597b5a3c502f535185dacc46c321bbb61"
	nginxImage = "nginx:1.29-alpine@sha256:5616878291a2eed594aee8db4dade5878cf7edcb475e59193904b198d9b830de"
	s3Image    = "versity/versitygw@sha256:6c597c8e9f7aa4ea25ebc1c414349949d1b385a08eac84705e1ec2a876bb8158"
	v6Image    = "es94111/assetpilot@sha256:e8a0a98c3f24751a9978fbe605b0a21e0880dc4ffcee22164a0a8473555a0c11" // v6.19.0，正式站升級前的版本
)

type options struct {
	image, platform, v6 string
	nginx               string
	keep                bool
	waitLocks           bool
}

type suite struct {
	name, what string
	run        func(*lab)
}

var suites = []suite{
	{"image", "映像的內容、權限與工具版本", checkImage},
	{"start", "唯讀環境下的首次啟動、設定、登入、記帳、照片、資料庫離線與停止", checkStart},
	{"upgrade", "v6 換成 v7，再換回 v6", checkUpgrade},
	{"backup17", "PostgreSQL 17 的備份與還原", func(l *lab) { checkBackup(l, postgres17, "17") }},
	{"backup19", "PostgreSQL 19 的備份與還原", func(l *lab) { checkBackup(l, postgres19, "19") }},
	{"stop-export", "匯出資料庫時停止與強制結束，之後接續", checkInterrupt(phases[0])},
	{"stop-upload", "上傳備份時停止與強制結束，之後接續", checkInterrupt(phases[1])},
	{"stop-verify", "讀回核對時停止與強制結束，之後接續", checkInterrupt(phases[2])},
	{"faults", "資料庫重新啟動、磁碟太小、密語錯誤與儲存桶不存在", checkFaults},
	{"schedule", "兩個執行個體同時跨過備份時段", checkSchedule},
	{"retention", "調小保留天數時只刪除過期的快照", checkRetention},
	{"app", "手機 App 送出的請求，v6 與 v7 逐一比較", checkPhone},
	{"nginx", "專案附的 nginx.conf：上傳大小、來源 IP 與憑證檔", checkNginx},
}

// commands 是正式資料副本的驗收與演練，用法見 copy.go 與 rehearse.go。
var commands = map[string]func(args []string) int{"copy": copyMain, "sample": sampleMain, "rehearse": rehearseMain, "app-calls": appCallsMain}

// interruptible 在按下 Ctrl+C 時取消，讓各項目清掉自己建立的東西。
func interruptible() (context.Context, context.CancelFunc) {
	return signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM)
}

func main() {
	if len(os.Args) == 2 && os.Args[1] == "s3-gate" {
		fmt.Fprintln(os.Stderr, serveGate())
		os.Exit(1)
	}
	if len(os.Args) == 2 && os.Args[1] == "providers" {
		fmt.Fprintln(os.Stderr, serveProviders())
		os.Exit(1)
	}
	if len(os.Args) > 1 {
		if run := commands[os.Args[1]]; run != nil {
			os.Exit(run(os.Args[2:]))
		}
	}
	var o options
	var only string
	var jobs int
	flag.StringVar(&o.image, "image", "", "要檢查的映像")
	flag.StringVar(&o.platform, "platform", "linux/amd64", "預期的架構")
	flag.StringVar(&o.v6, "v6", v6Image, "升級測試使用的 v6 映像")
	flag.StringVar(&o.nginx, "nginx", "../nginx.conf", "nginx.conf 的位置")
	flag.BoolVar(&o.keep, "keep", false, "失敗時保留容器，方便查看")
	flag.BoolVar(&o.waitLocks, "wait-locks", false, "強制結束後不介入，等備份庫的鎖真的過期。每次約 35 分鐘")
	flag.StringVar(&only, "run", "", "只執行列出的項目，用逗號分隔")
	flag.IntVar(&jobs, "jobs", 4, "同時執行的項目數")
	flag.Parse()
	selected := suites
	if only != "" {
		names := strings.Split(only, ",")
		selected = slices.DeleteFunc(slices.Clone(suites), func(s suite) bool { return !slices.Contains(names, s.name) })
		if len(selected) != len(names) {
			fmt.Fprintln(os.Stderr, "-run 含有不認得的項目")
			os.Exit(2)
		}
	}
	if o.image == "" || flag.NArg() > 0 {
		flag.Usage()
		os.Exit(2)
	}
	ctx, stop := interruptible()
	defer stop()
	if !runAll(ctx, o, selected, jobs) {
		stop()
		os.Exit(1)
	}
}

func runAll(ctx context.Context, o options, selected []suite, jobs int) bool {
	var wg sync.WaitGroup
	slots := make(chan struct{}, max(jobs, 1))
	failures := make([]error, len(selected))
	for i, s := range selected {
		wg.Go(func() {
			slots <- struct{}{}
			defer func() { <-slots }()
			start := time.Now()
			l := &lab{ctx: ctx, options: o, name: s.name, index: i, public: s.name == "app"}
			failures[i] = l.do(s.run)
			result := "通過"
			if failures[i] != nil {
				result = "失敗：" + failures[i].Error()
			}
			l.say("%s（%.1f 秒）", result, time.Since(start).Seconds())
		})
	}
	wg.Wait()
	ok := true
	fmt.Println()
	for i, s := range selected {
		mark := "OK  "
		if failures[i] != nil {
			mark, ok = "FAIL", false
		}
		fmt.Printf("%s  %-11s %s\n", mark, s.name, s.what)
	}
	return ok
}
