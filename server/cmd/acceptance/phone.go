package main

import (
	"bytes"
	"encoding/json"
	"encoding/json/jsontext"
	jsonv2 "encoding/json/v2"
	"fmt"
	"io"
	"maps"
	"net/http"
	"regexp"
	"slices"
	"strings"
	"time"

	"github.com/es94111/AssetPilot/server/internal/config"
	"github.com/es94111/AssetPilot/server/internal/keyring"
	"github.com/es94111/AssetPilot/server/internal/parity"
)

// 手機 App 的相容檢查。依 mobile/lib/api_client.dart 等檔案的寫法重現每個請求，同時送給 v6 與 v7。
// App 不會跟著伺服器更新，所以狀態碼、欄位、型別與登入 Cookie 都要相同。

// phone 是一支登入中的手機。
type phone struct {
	*app
	label  string
	device string
	os     string
	ledger string
	steps  []exchange
	saved  map[string]string // 之後的請求要用到的識別碼
}

// exchange 是一個請求與回應裡需要比較的部分。
type exchange struct {
	name   string
	status int
	header []string
	body   any
}

// appHeaders 對應 _headers()。
func (p *phone) appHeaders(path string, body bool) http.Header {
	h := http.Header{"Origin": {origin}, "User-Agent": {"AssetPilotApp (" + p.os + ")"}, "X-AssetPilot-Device-Id": {p.device}, "Accept-Encoding": {"gzip"}}
	if body {
		h.Set("Content-Type", "application/json")
	}
	if p.ledger != "" && !strings.HasPrefix(path, "/api/ledgers") {
		h.Set("X-Ledger-Id", p.ledger)
	}
	if p.cookie != "" {
		h.Set("Cookie", p.cookie)
	}
	return h
}

// raw 送出請求並記下結果。App 只從 Set-Cookie 取出 authToken，見 _captureCookie()。
func (p *phone) raw(name, method, path string, header http.Header, body io.Reader) (int, []byte, http.Header) {
	l := p.l
	r, err := http.NewRequestWithContext(l.ctx, method, "http://"+p.ip+":3000"+p.fill(path), body)
	l.must(err, "產生請求")
	r.Host, r.Header = "localhost:3000", header
	r.Header.Set("X-Forwarded-For", fmt.Sprintf("10.9.%d.%d", len(p.steps)/8, 1)) // 登入類的請求每個來源有次數上限
	resp, err := client.Do(r)
	l.must(err, p.label+" "+name)
	defer func() { _ = resp.Body.Close() }()
	reader := io.Reader(resp.Body)
	if resp.Header.Get("Content-Encoding") == "gzip" {
		reader = unzip(l, resp.Body)
	}
	content, err := io.ReadAll(reader)
	l.must(err, p.label+" "+name)
	p.steps = append(p.steps, exchange{name, resp.StatusCode, relevant(resp.Header), p.shape(content, resp.Header)})
	return resp.StatusCode, content, resp.Header
}

// send 對應 _send()。
func (p *phone) send(name, method, path string, body any) map[string]any {
	var reader io.Reader
	if body != nil {
		b, err := json.Marshal(body)
		p.l.must(err, "產生請求")
		reader = strings.NewReader(p.fill(string(b)))
	}
	_, content, _ := p.raw(name, method, path, p.appHeaders(path, body != nil), reader)
	out := map[string]any{}
	_ = json.Unmarshal(content, &out)
	return out
}

// save 記下回應裡的識別碼，之後用 {{名稱}} 帶入。
func (p *phone) save(name string, from map[string]any, key string) {
	value, _ := from[key].(string)
	last := p.steps[len(p.steps)-1]
	p.l.check(value != "", "%s 的「%s」得到 %d %v，沒有 %s，無法繼續", p.label, last.name, last.status, last.body, key)
	p.saved[name] = value
}

func (p *phone) fill(text string) string {
	for name, value := range p.saved {
		text = strings.ReplaceAll(text, "{{"+name+"}}", value)
	}
	return text
}

// capture 對應 _captureCookie() 與登入後的檢查。
func (p *phone) capture(name string, header http.Header) {
	joined := strings.Join(header.Values("Set-Cookie"), ",") // Dart 的 http 套件把多個 Set-Cookie 用逗號接起來
	m := regexp.MustCompile(`authToken=([^;,\s]+)`).FindStringSubmatch(joined)
	p.l.check(m != nil, "%s 的「%s」沒有送出 authToken，App 會顯示登入失敗", p.label, name)
	p.cookie = "authToken=" + m[1]
}

// relevant 是 App 或系統網路元件會用到的標頭。Cookie 的內容與時間每次不同，只比名稱與屬性。
func relevant(h http.Header) []string {
	var out []string
	for _, name := range []string{"Content-Type", "Cache-Control", "Location", "Retry-After", "Content-Disposition", "Access-Control-Allow-Origin"} {
		if v := h.Get(name); v != "" {
			out = append(out, name+": "+strings.ToLower(v))
		}
	}
	for _, line := range h.Values("Set-Cookie") {
		c, err := http.ParseSetCookie(line)
		if err != nil {
			out = append(out, "Set-Cookie 格式錯誤")
			continue
		}
		out = append(out, fmt.Sprintf("Set-Cookie: %s 有內容=%v 路徑=%s HttpOnly=%v Secure=%v SameSite=%d 天數=%d", c.Name, c.Value != "", c.Path, c.HttpOnly, c.Secure, c.SameSite, (c.MaxAge+3600)/86400))
	}
	return out
}

var (
	changing = regexp.MustCompile(`^([0-9a-f]{8}-[0-9a-f-]{27}|[0-9a-z]{16,40}|[A-Za-z0-9_-]{32,}|ap_[a-z_]+_[A-Za-z0-9_-]+|(personal|ledger|shared)[:_-].+|rs_\d{13}_[0-9a-z]+)$`)
	moment   = regexp.MustCompile(`\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d(\.\d+)?(Z|[+-]\d\d:\d\d)`)
	fileURL  = regexp.MustCompile(`/api/transactions/[^/"]+/attachments/[^/"]+/file`)
	integer  = regexp.MustCompile(`^-?\d+$`)
)

// shape 把識別碼與時間換成固定文字，其他內容原樣保留。
// Dart 的 as int 不接受 1.0，所以整數要維持整數的寫法。
func (p *phone) shape(body []byte, h http.Header) any {
	kind := h.Get("Content-Type")
	if !strings.Contains(kind, "json") && !bytes.HasPrefix(bytes.TrimSpace(body), []byte("[")) {
		if strings.HasPrefix(kind, "text/html") {
			return "網頁" // 內容由瀏覽器測試檢查
		}
		return sum(body)
	}
	var v any
	if jsonv2.Unmarshal(body, &v, parity.ExactNumbers) != nil {
		return "不是有效的 JSON：" + sum(body)
	}
	if p.label == "v6" {
		dashboard, _ := v.(map[string]any)
		recent, _ := dashboard["recent"].([]any)
		orderTiedFees(recent)
	}
	known := map[string]string{}
	for name, value := range p.saved {
		known[value] = "{{" + name + "}}"
	}
	return settle(v, known)
}

// v6 儀表板只依日期與建立時間倒排。同毫秒寫入的消費、手續費可能任一筆在前。
// Go 的手續費固定晚 1 毫秒。只整理 v6 互相連結且同時建立的這一對，保留 Go 的實際順序。
func orderTiedFees(recent []any) {
	for i := 1; i < len(recent); i++ {
		buy, _ := recent[i-1].(map[string]any)
		fee, _ := recent[i].(map[string]any)
		if buy["type"] != "expense" || fee["type"] != "expense" ||
			fmt.Sprint(buy["is_fx_fee"]) != "0" || fmt.Sprint(fee["is_fx_fee"]) != "1" ||
			idOf(buy) == "" || idOf(fee) == "" || buy["linked_id"] != idOf(fee) || fee["linked_id"] != idOf(buy) {
			continue
		}
		if dateOf(buy) != "" && dateOf(buy) == dateOf(fee) && buy["created_at"] != nil &&
			fmt.Sprint(buy["created_at"]) == fmt.Sprint(fee["created_at"]) {
			recent[i-1], recent[i] = recent[i], recent[i-1]
		}
	}
}

func settle(v any, known map[string]string) any {
	switch v := v.(type) {
	case map[string]any:
		out := make(map[string]any, len(v))
		for k, x := range v {
			if out[k] = settle(x, known); k == "challenge" {
				out[k] = "<挑戰碼>"
			}
		}
		return out
	case []any:
		// 還款與轉帳的兩筆在同一毫秒建立，先後由隨機的識別碼決定，每次執行都不同。
		v = slices.Clone(v)
		slices.SortStableFunc(v, func(a, b any) int {
			x, _ := a.(map[string]any)
			y, _ := b.(map[string]any)
			if x["linked_id"] == nil || y["linked_id"] == nil || fmt.Sprint(x["date"], x["created_at"]) != fmt.Sprint(y["date"], y["created_at"]) {
				return 0
			}
			return strings.Compare(fmt.Sprint(x["type"]), fmt.Sprint(y["type"]))
		})
		out := make([]any, len(v))
		for i, x := range v {
			out[i] = settle(x, known)
		}
		return out
	case string:
		if name := known[v]; name != "" {
			return name
		}
		if changing.MatchString(v) {
			return "<識別碼>"
		}
		return fileURL.ReplaceAllString(moment.ReplaceAllString(v, "<時間>"), "<照片>")
	case jsontext.Value:
		if text := string(v); integer.MatchString(text) {
			if len(text) == 13 {
				return "<毫秒>"
			}
			return "整數 " + text
		}
		return "小數 " + string(v)
	}
	return v
}

// checkPhone 對兩個版本執行相同的流程，逐一比較。
func checkPhone(l *lab) {
	db := l.postgres("postgres", postgres17)
	extra, apple := l.providers()
	public, private, err := config.NewVAPIDKeys()
	l.must(err, "產生推播金鑰")
	env := map[string]string{
		"VAPID_PUBLIC_KEY": public, "VAPID_PRIVATE_KEY": private,
		"JWT_SECRET": random(32), "API_TOKEN_ENCRYPTION_KEY": random(32), "PHOTO_MASTER_KEY": "", "NOTIFICATION_AI_SETTINGS_KEY": random(32),
		"GOOGLE_CLIENT_ID": googleClient, "GOOGLE_CLIENT_SECRET": "sample", "GOOGLE_OAUTH_REDIRECT_URIS": origin + "/app/google-callback", "APPLE_CLIENT_ID": appleClient,
	}
	for name, value := range env { // 全部是這一次產生的測試金鑰
		extra = append(extra, "--env", name+"="+value)
	}
	start := func(name, image string) *app {
		uploads := l.volume(name + "-uploads")
		l.docker("run", "--rm", "--network", "none", "--volume", uploads+":/uploads", "--entrypoint", "chown", postgres17, "1001:1001", "/uploads")
		return l.startApp(name, image, db, slices.Concat(extra, []string{"--volume", uploads + ":/app/uploads"})...)
	}
	first := start("app-v6", l.v6)
	key := first.setup()
	session := first.cookie
	first.stop()
	sealed, err := keyring.EncryptSecret("sample", env["NOTIFICATION_AI_SETTINGS_KEY"])
	l.must(err, "加密")
	db.query("assetpilot", "INSERT INTO notification_ai_settings (id, endpoint, model, key_encrypted, enabled, revision) VALUES (1, 'https://"+aiHost+"/v1', 'sample', '"+sealed+"', 1, 'r1')")

	device := random(16)
	play := func(a *app, label string) []exchange {
		a.cookie = session
		a.waitReady(2 * time.Minute) // 啟動檢查通過以前，需要登入的功能會回 503
		a.cookie = ""
		p := &phone{app: a, label: label, device: device, os: "Android", saved: map[string]string{}}
		copied := *key
		p.journey(&copied, apple)
		a.stop()
		return p.steps
	}
	// 兩個版本輪流使用同一個起點：先複製，再各自執行。
	db.query("postgres", "CREATE DATABASE keep TEMPLATE assetpilot")
	first.start()
	before := play(first, "v6")
	db.query("postgres", "DROP DATABASE assetpilot")
	db.query("postgres", "CREATE DATABASE assetpilot TEMPLATE keep")
	after := play(start("app-v7", l.image), "v7")
	compareExchanges(l, before, after)
}

func compareExchanges(l *lab, before, after []exchange) {
	l.check(len(before) == len(after), "兩個版本執行的步驟數不同：%d 與 %d", len(before), len(after))
	var bad []string
	refused, shown, changed := 0, 0, 0
	for i, a := range before {
		b := after[i]
		where := fmt.Sprintf("%d. %s", i+1, a.name)
		if d := decided[a.name]; d.why != "" && b.status == d.status {
			l.say("%-3d v6 回 %d、v7 回 %d %s（%s）", i+1, a.status, b.status, a.name, d.why)
			changed++
			continue
		}
		if a.status != b.status {
			bad = append(bad, fmt.Sprintf("%s：狀態碼 v6=%d v7=%d", where, a.status, b.status))
			continue
		}
		if a.status >= 400 {
			refused++
			if !slices.Contains(refusals, a.name) {
				bad = append(bad, fmt.Sprintf("%s：兩個版本都回 %d，沒有測到成功的情況", where, a.status))
			}
		}
		if !slices.Equal(a.header, b.header) {
			bad = append(bad, fmt.Sprintf("%s：標頭 v6=%q v7=%q", where, a.header, b.header))
		}
		if strings.HasPrefix(a.name, "更新紀錄") {
			b.body = withoutNewer(a.body, b.body)
		}
		for _, d := range differences("", a.body, b.body) {
			if !slices.ContainsFunc(expected, func(e [2]string) bool { return e[0] == a.name && e[1] == d.field }) {
				bad = append(bad, fmt.Sprintf("%s：欄位 %s %s", where, d.field, d.what))
			}
		}
		l.say("%-3d %d %s", i+1, a.status, a.name)
		if len(bad) > shown {
			x, _ := json.Marshal(a.body)
			y, _ := json.Marshal(b.body)
			bad[len(bad)-1] += fmt.Sprintf("\n    v6 %.600s\n    v7 %.600s", x, y)
			shown = len(bad)
		}
	}
	l.check(len(bad) == 0, "App 會看到不同的結果：\n%s", strings.Join(bad, "\n"))
	l.say("%d 個 App 請求在 v6 與 v7 的狀態碼、標頭、Cookie、欄位、型別與內容都相同，其中 %d 個是兩個版本都會拒絕的請求。另外有 %d 個是已經決定改變的規則", len(before)-changed, refused, changed)
}

// withoutNewer 去掉 v7 比 v6 新的版本紀錄，剩下的要和 v6 完全相同。版本欄位等於最新的一筆時才換成 v6 的。
func withoutNewer(old, now any) any {
	before, _ := old.(map[string]any)
	after, _ := now.(map[string]any)
	was, _ := before["releases"].([]any)
	list, _ := after["releases"].([]any)
	newer := len(list) - len(was)
	if newer <= 0 {
		return now
	}
	out := maps.Clone(after)
	out["releases"] = list[newer:]
	latest, _ := list[0].(map[string]any)
	for _, name := range []string{"currentVersion", "latestVersion", "localCurrentVersion"} {
		if after[name] == latest["version"] {
			out[name] = before[name]
		}
	}
	return out
}

// expected 是確認過、App 不受影響的差異：步驟名稱與欄位。App 只讀取認得的欄位，多出來的不影響。
var expected = [][2]string{
	{"帳本清單", "[1]/timezone"},
	{"登入畫面的設定", "/appleClientId"}, // Apple 登入關閉後是空值，App 不會顯示按鈕
	{"登入畫面的設定", "/appleEnabled"},
	{"固定收支清單", "[1]/isActive"},       // 前一步的切換在 v7 才會成功
	{"固定收支清單", "[1]/originalAmount"}, // 外幣的原幣金額，新的介面才讀
	{"定期定額清單", "[1]/lastBoughtDate"}, // 網頁用來說明停住的原因，App 沒有讀取
	{"定期定額清單", "[1]/stopReason"},
	{"定期定額清單", "[1]/stopSince"},
	{"帳本清單", "[1]/createdAt"}, // v6.19.0 的個人帳本沒有記錄建立時間，App 不使用這個欄位
	// 新版管理頁用 appleLinked 標示這兩個測試帳號是否連結 Apple。
	{"管理：使用者", "[1]/appleLinked"},
	{"管理：使用者", "[2]/appleLinked"},
	// 外幣帳戶的期初餘額保留兩位小數，v6 會變成整數。
	{"新增美元帳戶", "/initialBalance"},
	{"帳戶清單", "[3]/initialBalance"}, {"帳戶清單", "[3]/initial_balance"}, {"帳戶清單", "[3]/balance"}, {"帳戶清單", "[3]/twdAccumulated"},
	// 新介面用的漲跌與合計。
	{"持股", "/portfolioSummary/bookProfitTwd"}, {"持股", "/portfolioSummary/realizedTwd"}, {"持股", "/portfolioSummary/totalReturnTwd"},
	{"持股", "/portfolioSummary/dayChangeTwd"}, {"持股", "/portfolioSummary/dayChangePercent"}, {"持股", "/portfolioSummary/dayChangeComplete"}, {"持股", "/portfolioSummary/dayDate"}, {"持股", "/portfolioSummary/dayChangePending"},
	{"持股", "/stocks[1]/previousClose"}, {"持股", "/stocks[1]/quoteDate"}, {"持股", "/stocks[1]/dayChange"}, {"持股", "/stocks[1]/dayChangePercent"}, {"持股", "/stocks[1]/dayGainTwd"},
	{"持股", "/stocks[1]/fxRateMissing"}, {"持股", "/stocks[1]/realizedPLTwd"},
	{"App 連結驗證檔 /.well-known/apple-app-site-association", "/applinks/details[1]/components"}, // 只把邀請的網址交給 App，帳本頁的一般網址留在瀏覽器
	{"切換到共用帳本：帳戶", ""}, {"切換到共用帳本：帳戶", "[1]"}, // 新的共用帳本先放好一個「現金」帳戶，多出第二個仍然算差異
	{"管理：系統設定", "/invitedRegistration"}, {"管理：修改系統設定", "/invitedRegistration"}, // 新的管理頁說明用，舊的 App 不會讀
}

// refusals 是兩個版本都該拒絕的步驟。不在這裡的步驟都要成功，否則等於沒有測到。
// 最後幾個是 v6 的問題，v7 已經改變的列在 decided。
var refusals = []string{
	"沒有登入時讀取", "票券：裝置識別不符", "票券：沒有裝置識別", "票券：不能用第二次", "不能記在父分類", "金額不正確", "還原 AI 建立的交易", "還原 AI 修改的備註",
	"不同幣別不能直接轉帳", "刪除不存在的交易", "不存在的發票", "調整不存在的發票品項", "帶 Cookie 但沒有 Origin 的寫入", "賣超", "邀請碼無效", "擁有者不能離開", "帳本已經不是成員",
	"Android 桌面小工具：登入過期", "登出後不能再讀取", "Google：綁定碼不符", "Google：返回網址不在清單", "Google：授權碼無效",
	"通知擷取：同意的版本不符", "背景通知：憑證無效", "背景通知：格式錯誤", "背景通知：停用之後", "管理：加密照片", "刪除帳號時信箱不符",
	"Google：取得完整性檢查碼", "Apple：取得 state（login）", "Apple：nonce 不符", "Apple：登入", "切換固定收支（App 送的是 POST）", "上傳不是圖片的檔案",
	"網頁下載 App 的版本（沒有設定 S3）",
}

// decided 是 Evan 已經決定改變的規則，以及 v7 改變後的狀態碼。還沒整合的分支仍然和 v6 相同，兩種都可以。
// App 會顯示伺服器回傳的說明。
var decided = map[string]struct {
	status int
	why    string
}{
	"刪除會讓持股變成負數的買進":         {400, "STK-04：剩下的交易會讓持股變成負數時拒絕刪除"},
	"切換固定收支（App 送的是 POST）":  {200, "v7 也接受 POST，App 才能使用"},
	"上傳不是圖片的檔案":             {400, "選錯檔案不是伺服器錯誤"},
	"Google：取得完整性檢查碼":       {200, "登入前也能取得，Android 的完整性檢查才會生效"},
	"Apple：取得 state（login）": {410, appleClosed},
	"Apple：nonce 不符":        {410, appleClosed},
	"Apple：登入":              {410, appleClosed},
}

const appleClosed = "Apple 登入已關閉，App 顯示伺服器回傳的說明"
