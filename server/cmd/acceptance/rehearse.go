package main

import (
	"context"
	"encoding/base64"
	"flag"
	"fmt"
	"os"
	"path/filepath"
	"regexp"
	"slices"
	"strings"
	"time"
)

// 演練：用合成資料證明驗收工具會通過正確的副本，也抓得到故意放進去的錯誤。
//
//	go run ./cmd/acceptance rehearse -image <v7> [-sample <sample 產生的資料夾>] [-run clean,amount,...]
type drill struct {
	name, what string
	fault      string            // 放進 v7 副本的錯誤
	keys       map[string]string // 換掉的金鑰
	dump       bool              // 改用 pg_dump 檔
	snapshot   bool              // 改用 Restic 快照
	secrets    bool              // 只做到加密資料的檢查
	plain      bool              // 改用沒有啟用金鑰環的資料
	want       []string          // 報告必須出現的內容
}

func drills() []drill {
	other := base64.StdEncoding.EncodeToString([]byte(random(16)))
	return []drill{
		{name: "clean", what: "正確的 .apb 副本要通過", want: []string{"結果：通過", "沒有 Google 也沒有 Passkey 的啟用帳號有 3 個（使用者 ", "其中 0 個是管理員", "1 個還有沒用過的復原碼", "有 3 張照片存在伺服器本機（另有 1 張在 S3）", "個定期定額很久沒有執行"}},
		{name: "dump", what: "正確的 pg_dump 副本要通過", dump: true, secrets: true, want: []string{"加密檢查都通過"}},
		{name: "snapshot", what: "正確的 Restic 快照要通過，S3 的照片也解得開", snapshot: true, secrets: true, want: []string{"加密檢查都通過", "本機照片：3 筆都解得開", "S3 照片（由快照解密）：1 筆都解得開"}},
		{name: "amount", what: "一筆交易的金額多 1 元", fault: "amount", want: []string{"結果：不通過", "個人帳本的月報表：", "個人帳本的總資產：", "個人帳本的匯出檔：", "交易 CSV，欄位", "數字不同"}},
		{name: "row", what: "少一筆交易", fault: "row", want: []string{"結果：不通過", "個人帳本的帳戶與餘額：", "個人帳本的月報表：", "v7 少了這一筆", "筆數不同"}},
		{name: "shares", what: "一筆股票交易多 1 股", fault: "shares", want: []string{"結果：不通過", "個人帳本的持股與成本：", "個人帳本的已實現與未實現損益："}},
		{name: "key-photo", what: "換掉照片金鑰", keys: map[string]string{"PHOTO_MASTER_KEY": other}, secrets: true, plain: true, want: []string{"照片金鑰：1 筆中有 1 筆解不開（使用者 1）", "PHOTO_MASTER_KEY"}},
		{name: "key-webhook", what: "換掉 Webhook 金鑰", keys: map[string]string{"API_TOKEN_ENCRYPTION_KEY": random(32)}, secrets: true, plain: true, want: []string{"3 筆中有 3 筆解不開（使用者 2）", "API_TOKEN_ENCRYPTION_KEY"}},
		{name: "key-ai", what: "換掉 AI 服務金鑰", keys: map[string]string{"NOTIFICATION_AI_SETTINGS_KEY": random(32)}, secrets: true, want: []string{"NOTIFICATION_AI_SETTINGS_KEY"}},
		{name: "key-invoice", what: "換掉發票金鑰", keys: map[string]string{"INVOS_CONNECTION_ENCRYPTION_KEY": other}, secrets: true, want: []string{"INVOS_CONNECTION_ENCRYPTION_KEY"}},
		{name: "key-push", what: "少了推播金鑰", keys: map[string]string{"VAPID_PRIVATE_KEY": ""}, secrets: true, want: []string{"VAPID_PUBLIC_KEY"}},
		{name: "key-root", what: "換掉根金鑰", keys: map[string]string{"KEYRING_ROOT_KEK": other}, secrets: true, want: []string{"沒有完成", "KEYRING_ROOT_KEK"}},
		{name: "key-login", what: "換掉登入金鑰", keys: map[string]string{"JWT_SECRET": random(32)}, secrets: true, plain: true, want: []string{"**登入金鑰**", "JWT_SECRET"}},
		{name: "open-network", what: "網路可以對外連線", fault: "open-network", want: []string{"沒有完成", "可以對外連線"}},
		{name: "passphrase", what: "備份密語錯誤", fault: "passphrase", want: []string{"沒有完成", "備份密語不對"}},
	}
}

func rehearseMain(args []string) int {
	set := flag.NewFlagSet("rehearse", flag.ExitOnError)
	o, c := options{}, copyOptions{}
	copyFlags(set, &o, &c)
	sample := set.String("sample", "", "sample 產生的資料夾，沒有提供時現場產生。沒有啟用金鑰環的那一份放在同名加上 -plain 的資料夾")
	only := set.String("run", "", "只執行列出的項目，用逗號分隔")
	_ = set.Parse(args)
	if o.image == "" {
		set.Usage()
		return 2
	}
	ctx, stop := interruptible()
	defer stop()
	work, err := os.MkdirTemp("", copyPrefix+"rehearse-*")
	if err != nil {
		return exitCode(err)
	}
	defer func() { _ = os.RemoveAll(work) }()
	if *sample == "" {
		*sample = filepath.Join(work, "sample")
		if sampleMain([]string{"-out", *sample, "-v6", o.v6}) != 0 || sampleMain([]string{"-out", *sample + "-plain", "-v6", o.v6, "-keyring=false"}) != 0 {
			return 1
		}
	}
	var lines []string
	bad := 0
	for _, d := range drills() {
		if *only != "" && !slices.Contains(strings.Split(*only, ","), d.name) {
			continue
		}
		started := time.Now()
		text, err := d.play(ctx, o, c, *sample, work)
		result := "OK  "
		if err != nil {
			result, bad = "FAIL", bad+1
			fmt.Println(text)
		}
		line := fmt.Sprintf("%s  %-12s %s（%.0f 秒）", result, d.name, d.what, time.Since(started).Seconds())
		if err != nil {
			line += "：" + err.Error()
		}
		fmt.Println(line)
		lines = append(lines, line)
	}
	fmt.Println("\n" + strings.Join(lines, "\n"))
	return min(bad, 1)
}

// play 執行一次演練，核對報告的內容，並確認報告沒有任何金鑰或個人資料。
func (d drill) play(ctx context.Context, o options, c copyOptions, sample, work string) (string, error) {
	if d.plain {
		sample += "-plain"
	}
	b, err := os.ReadFile(filepath.Join(sample, "keys.env"))
	if err != nil {
		return "", err
	}
	keys := string(b)
	c.backup, c.passphraseFile, c.photos = filepath.Join(sample, "backup.apb"), filepath.Join(sample, "passphrase.txt"), filepath.Join(sample, "photos")
	if d.dump {
		c.backup = filepath.Join(sample, "backup.dump")
	}
	if d.snapshot {
		c.backup, c.photos = filepath.Join(sample, "snapshot"), ""
	}
	c.fault, c.secretsOnly = d.fault, d.secrets
	for name, value := range d.keys {
		keys = regexp.MustCompile(`(?m)^`+name+`=.*$`).ReplaceAllString(keys, name+"="+value)
	}
	c.keys = filepath.Join(work, "keys.env")
	if err := os.WriteFile(c.keys, []byte(keys), 0o600); err != nil {
		return "", err
	}
	if d.fault == "passphrase" {
		c.passphraseFile = filepath.Join(work, "passphrase.txt")
		if err := os.WriteFile(c.passphraseFile, []byte("this is not the passphrase\n"), 0o600); err != nil {
			return "", err
		}
	}
	r, err := runCopy(ctx, o, c)
	text := r.text(err)
	if c.out != "" {
		if err := os.WriteFile(c.out+"-"+d.name+".md", []byte(text), 0o600); err != nil {
			return text, err
		}
	}
	for _, want := range d.want {
		if !strings.Contains(text, want) {
			return text, fmt.Errorf("報告沒有提到「%s」", want)
		}
	}
	for name, value := range parseKeys(keys) {
		if len(value) > 8 && name != "APP_URL" && strings.Contains(text, value) {
			return text, fmt.Errorf("報告出現 %s 的內容", name)
		}
	}
	for _, private := range []string{"example.com", "合成", "薪轉戶", "甲卡", "標籤1", "三餐", "sample-", "影音訂閱"} {
		if strings.Contains(text, private) {
			return text, fmt.Errorf("報告出現個人資料「%s」", private)
		}
	}
	return text, nil
}
