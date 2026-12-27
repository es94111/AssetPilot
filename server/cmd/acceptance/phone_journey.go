package main

import (
	"bytes"
	"compress/gzip"
	"encoding/base64"
	"fmt"
	"io"
	"net/http"
	"strings"
	"time"
)

type step struct {
	name, method, path string
	body               any
	save               map[string]string // 名稱 → 回應欄位
}

func (p *phone) run(steps []step) {
	for _, s := range steps {
		out := p.send(s.name, s.method, s.path, s.body)
		for name, key := range s.save {
			p.save(name, out, key)
		}
	}
}

func unzip(l *lab, r io.Reader) io.Reader {
	z, err := gzip.NewReader(r)
	l.must(err, "解壓縮回應")
	return z
}

// journey 是一位使用者在手機上做的事，依序執行。
func (p *phone) journey(key *passkey, apple func(nonce, subject, email string) string) {
	p.landing()
	p.passkeySignIn(key)
	p.bookkeeping()
	p.photos()
	p.investments()
	p.ledgers()
	p.settings()
	p.widget()
	p.send("登出", "POST", "/api/auth/logout", nil)
	p.send("登出後不能再讀取", "GET", "/api/accounts", nil)
	p.cookie = ""
	p.google()
	p.apple(apple)
	p.os = "iOS" // 通知擷取只有 iPhone 版
	p.passkeySignIn(key)
	p.notifications()
	p.admin()
	p.send("刪除會讓持股變成負數的買進", "DELETE", "/api/stock-transactions/{{buy}}", nil) // 兩個版本的規則不同，之後不能再比較持股
	p.send("刪除帳號時信箱不符", "DELETE", "/api/account/settings/delete", fields{"confirmEmail": "wrong@example.com"})
	p.send("最後登出", "POST", "/api/auth/logout", nil)
}

// landing 是登入以前的請求，以及系統驗證 App 連結時讀取的檔案。
func (p *phone) landing() {
	p.send("登入畫面的設定", "GET", "/api/config", nil)
	p.send("沒有登入時讀取", "GET", "/api/auth/me", nil)
	system := func() http.Header { return http.Header{"User-Agent": {"Google-Associations"}} }
	for _, path := range []string{"/.well-known/assetlinks.json", "/.well-known/apple-app-site-association"} {
		status, body, _ := p.raw("App 連結驗證檔 "+path, "GET", path, system(), nil)
		p.l.check(status == 200 && len(body) > 50, "%s 的 %s 得到 %d，App 連結會失效", p.label, path, status)
	}
	browser := func() http.Header {
		return http.Header{"User-Agent": {"Mozilla/5.0 (Linux; Android 15) Chrome/130"}, "Accept": {"text/html"}}
	}
	p.raw("用瀏覽器開啟 Passkey 登入頁", "GET", "/app/passkey-login?deviceNonce=sample", browser(), nil)
	p.raw("Google 登入後返回的網頁", "GET", "/app/google-callback?code=sample&state=sample", browser(), nil)
}

// passkeySignIn 對應 passkey_auth.dart：瀏覽器完成 Passkey，App 再用一次性票券換登入。
func (p *phone) passkeySignIn(key *passkey) {
	const nonce = "device-nonce-sample-0123456789abcdef"
	browser := func(cookie string) http.Header {
		h := http.Header{"Origin": {origin}, "User-Agent": {"Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X)"}, "Content-Type": {"application/json"}}
		if cookie != "" {
			h.Set("Cookie", cookie)
		}
		return h
	}
	web := func(name, method, path string, body any, cookie string) (map[string]any, http.Header) {
		var out map[string]any
		var reader io.Reader
		if body != nil {
			reader = bytes.NewReader(encode(p.l, body))
		}
		_, content, header := p.raw(name, method, path, browser(cookie), reader)
		decodeInto(content, &out)
		return out, header
	}
	issued, _ := web("瀏覽器：取得 Passkey 挑戰", "GET", "/api/auth/passkey/challenge", nil, "")
	challenge, _ := issued["challenge"].(string)
	_, header := web("瀏覽器：Passkey 登入", "POST", "/api/auth/passkey/login", fields{"authentication": key.assertion(challenge), "challengeKey": issued["key"], "turnstileToken": ""}, "")
	p.capture("瀏覽器：Passkey 登入", header)
	session := p.cookie
	p.cookie = ""
	ticket := func() map[string]any {
		out, _ := web("瀏覽器：取得 App 票券", "POST", "/api/app/auth-ticket?deviceNonce="+nonce, nil, session)
		return out
	}
	exchange := func(name string, body fields) http.Header {
		_, _, header := p.raw(name, "POST", "/api/app/auth-ticket/exchange", p.appHeaders("/api/app/auth-ticket/exchange", true), bytes.NewReader(encode(p.l, body)))
		return header
	}
	exchange("票券：裝置識別不符", fields{"ticket": ticket()["ticket"], "deviceNonce": "other"})
	exchange("票券：沒有裝置識別", fields{"ticket": ticket()["ticket"]})
	good := fields{"ticket": ticket()["ticket"], "deviceNonce": nonce}
	p.capture("票券：換成登入", exchange("票券：換成登入", good))
	exchange("票券：不能用第二次", good)
	p.send("登入者資料", "GET", "/api/auth/me", nil)
	p.send("登入裝置清單", "GET", "/api/account/sessions", nil)
}

// google 對應 google_auth.dart 與 googleLogin()。沒有完整性代碼時照樣登入。
func (p *phone) google() {
	code := func(name, email string, change func(fields)) http.Header {
		issued := p.send("Google：取得 state", "GET", "/api/auth/google/state", nil)
		p.send("Google：取得完整性檢查碼", "GET", "/api/app/integrity/nonce", nil)
		body := fields{"code": email, "redirect_uri": origin + "/app/google-callback", "state": issued["state"], "bindingToken": issued["bindingToken"]}
		change(body)
		_, _, header := p.raw(name, "POST", "/api/auth/google", p.appHeaders("/api/auth/google", true), bytes.NewReader(encode(p.l, body)))
		return header
	}
	code("Google：綁定碼不符", "smoke@example.com", func(b fields) { b["bindingToken"] = "other" })
	code("Google：返回網址不在清單", "smoke@example.com", func(b fields) { b["redirect_uri"] = "https://evil.example.com/" })
	code("Google：授權碼無效", "invalid", func(fields) {})
	p.capture("Google：登入既有帳號", code("Google：登入既有帳號", "smoke@example.com", func(fields) {}))
	p.send("Google 登入後的資料", "GET", "/api/auth/me", nil)
	p.send("Google 使用者登出", "POST", "/api/auth/logout", nil)
	p.cookie = ""
	p.capture("Google：新使用者註冊", code("Google：新使用者註冊", "new@example.com", func(fields) {}))
	p.send("新使用者的帳戶", "GET", "/api/accounts", nil)
	p.send("新使用者登出", "POST", "/api/auth/logout", nil)
	p.cookie = ""
}

// apple 對應 apple_auth.dart 與 appleLogin()、appleLink()、appleUnlink()。
func (p *phone) apple(token func(nonce, subject, email string) string) {
	sign := func(name, flow, path string, wrongNonce bool) (int, http.Header) {
		issued := p.send("Apple：取得 state（"+flow+"）", "GET", "/api/auth/apple/state?flow="+flow, nil)
		nonce, _ := issued["nonce"].(string)
		if wrongNonce {
			nonce = "other"
		}
		body := fields{"identityToken": token(nonce, "apple-1", "smoke@example.com"), "state": issued["state"], "bindingToken": issued["bindingToken"]}
		status, _, header := p.raw(name, "POST", path, p.appHeaders(path, true), bytes.NewReader(encode(p.l, body)))
		return status, header
	}
	sign("Apple：nonce 不符", "login", "/api/auth/apple", true)
	if status, header := sign("Apple：登入", "login", "/api/auth/apple", false); status == 200 {
		p.capture("Apple：登入", header)
		p.send("Apple 登入後的資料", "GET", "/api/auth/me", nil)
		sign("Apple：綁定", "link", "/api/account/link-apple", false)
		p.raw("Apple：解除綁定", "POST", "/api/account/unlink-apple", p.appHeaders("/api/account/unlink-apple", true), nil)
		p.send("Apple 使用者登出", "POST", "/api/auth/logout", nil)
	}
	p.cookie = ""
}

func (p *phone) bookkeeping() {
	p.run([]step{
		{name: "新增銀行帳戶", method: "POST", path: "/api/accounts", body: fields{"name": "手機銀行", "category": "bank", "currency": "TWD", "initialBalance": 50000}, save: map[string]string{"bank": "id"}},
		{name: "新增美元帳戶", method: "POST", path: "/api/accounts", body: fields{"name": "美元", "category": "bank", "currency": "USD", "initialBalance": 1000.5}, save: map[string]string{"usd": "id"}},
		{name: "新增信用卡", method: "POST", path: "/api/accounts", body: fields{"name": "信用卡", "category": "credit_card", "currency": "TWD", "initialBalance": 0, "linkedBankId": "{{bank}}", "overseasFeeRate": 1.5, "statementClosingDay": 15}, save: map[string]string{"card": "id"}},
		{name: "帳戶清單", method: "GET", path: "/api/accounts"},
		{name: "修改帳戶", method: "PUT", path: "/api/accounts/{{usd}}", body: fields{"name": "美元戶", "excludeFromTotal": true}},
		{name: "帳單週期", method: "GET", path: "/api/accounts/{{card}}/cycles?count=3"},
		{name: "新增父分類", method: "POST", path: "/api/categories", body: fields{"name": "手機", "type": "expense", "color": "#112233"}, save: map[string]string{"parent": "id"}},
		{name: "不能記在父分類", method: "POST", path: "/api/transactions", body: fields{"type": "expense", "amount": 1, "currency": "TWD", "date": "2026-12-01", "categoryId": "{{parent}}", "accountId": "{{bank}}"}},
		{name: "新增子分類", method: "POST", path: "/api/categories", body: fields{"name": "手機分類", "type": "expense", "color": "#112233", "parentId": "{{parent}}"}, save: map[string]string{"category": "id"}},
		{name: "修改分類", method: "PUT", path: "/api/categories/{{category}}", body: fields{"name": "手機分類二", "type": "expense", "color": "#445566", "parentId": "{{parent}}"}},
		{name: "分類清單", method: "GET", path: "/api/categories"},
		{name: "新增交易", method: "POST", path: "/api/transactions", body: fields{"type": "expense", "amount": 120, "currency": "TWD", "date": "2026-12-01", "categoryId": "{{category}}", "accountId": "{{bank}}", "note": "午餐", "excludeFromStats": false}, save: map[string]string{"tx": "id"}},
		{name: "新增外幣刷卡", method: "POST", path: "/api/transactions", body: fields{"type": "expense", "amount": 25.5, "originalAmount": 25.5, "currency": "USD", "fxRate": 31.5, "date": "2026-12-02", "categoryId": "{{category}}", "accountId": "{{card}}", "note": "線上購物", "excludeFromStats": false}, save: map[string]string{"foreign": "id"}},
		{name: "離線草稿：第一次送出", method: "POST", path: "/api/transactions", body: fields{"type": "expense", "amount": 66, "currency": "TWD", "date": "2026-12-03", "categoryId": nil, "accountId": "{{bank}}", "note": "離線", "excludeFromStats": false, "clientRef": "0123456789abcdef0123456789abcdef"}, save: map[string]string{"draft": "id"}},
		{name: "離線草稿：重送不會重複入帳", method: "POST", path: "/api/transactions", body: fields{"type": "expense", "amount": 66, "currency": "TWD", "date": "2026-12-03", "categoryId": nil, "accountId": "{{bank}}", "note": "離線", "excludeFromStats": false, "clientRef": "0123456789abcdef0123456789abcdef"}},
		{name: "離線草稿：同一個識別但金額不同", method: "POST", path: "/api/transactions", body: fields{"type": "expense", "amount": 67, "currency": "TWD", "date": "2026-12-03", "accountId": "{{bank}}", "note": "離線", "clientRef": "0123456789abcdef0123456789abcdef"}},
		{name: "交易清單", method: "GET", path: "/api/transactions?limit=100&sort=date_desc&page=1"},
		{name: "交易清單（統計與發票）", method: "GET", path: "/api/transactions?limit=2&sort=date_desc&includedInStats=1&includeLinkedInvoice=1&type=expense&page=1"},
		{name: "交易清單（最後一頁之後）", method: "GET", path: "/api/transactions?limit=100&sort=date_desc&page=9"},
		{name: "搜尋交易", method: "GET", path: "/api/transactions?limit=100&sort=date_desc&keyword=%E5%8D%88%E9%A4%90&page=1"},
		{name: "報表的分類明細", method: "GET", path: "/api/transactions?limit=100&sort=date_desc&includedInStats=1&dateFrom=2026-12-01&dateTo=2026-12-31&type=expense&categoryId={{category}}&categorySource=report&page=1"},
		{name: "修改交易", method: "PUT", path: "/api/transactions/{{tx}}", body: fields{"type": "expense", "amount": 135.5, "currency": "TWD", "date": "2026-12-01", "categoryId": "{{category}}", "accountId": "{{bank}}", "note": "午餐加飲料", "excludeFromStats": true}},
		{name: "金額不正確", method: "POST", path: "/api/transactions", body: fields{"type": "expense", "amount": 0, "date": "2026-12-01"}},
		{name: "還原 AI 建立的交易", method: "POST", path: "/api/transactions/{{tx}}/restore-ai-created"},
		{name: "讀取 AI 修改前的備註", method: "GET", path: "/api/transactions/{{tx}}/restore-ai-note"},
		{name: "還原 AI 修改的備註", method: "POST", path: "/api/transactions/{{tx}}/restore-ai-note", body: fields{"expectedUpdatedAt": 1}},
		{name: "新增現金帳戶", method: "POST", path: "/api/accounts", body: fields{"name": "錢包", "category": "cash", "currency": "TWD", "initialBalance": 0}, save: map[string]string{"cash": "id"}},
		{name: "轉帳", method: "POST", path: "/api/transactions/transfer", body: fields{"fromAccountId": "{{bank}}", "toAccountId": "{{cash}}", "amount": 3150, "date": "2026-12-04", "note": "提款"}},
		{name: "不同幣別不能直接轉帳", method: "POST", path: "/api/transactions/transfer", body: fields{"fromAccountId": "{{bank}}", "toAccountId": "{{usd}}", "amount": 3150, "date": "2026-12-04", "note": "換匯"}},
		{name: "可還款的卡片", method: "GET", path: "/api/accounts/{{bank}}/repayment-cards"},
		{name: "信用卡還款", method: "POST", path: "/api/accounts/credit-card-repayment", body: fields{"fromAccountId": "{{bank}}", "date": "2026-12-05", "totalAmount": 500}},
		{name: "儀表板", method: "GET", path: "/api/dashboard?yearMonth=2026-12"},
		{name: "儀表板版面", method: "GET", path: "/api/user/settings/dashboard"},
		{name: "報表", method: "GET", path: "/api/reports?type=expense&from=2026-12-01&to=2026-12-31"},
		{name: "新增預算", method: "POST", path: "/api/budgets", body: fields{"categoryId": "{{category}}", "amount": 3000, "yearMonth": "2026-12"}, save: map[string]string{"budget": "id"}},
		{name: "修改預算", method: "PUT", path: "/api/budgets/{{budget}}", body: fields{"categoryId": "{{category}}", "amount": 3500, "yearMonth": "2026-12"}},
		{name: "預算清單", method: "GET", path: "/api/budgets?yearMonth=2026-12"},
		{name: "刪除預算", method: "DELETE", path: "/api/budgets/{{budget}}"},
		{name: "新增固定收支", method: "POST", path: "/api/recurring", body: fields{"type": "expense", "amount": 390, "frequency": "monthly", "startDate": "2030-01-31", "categoryId": "{{category}}", "accountId": "{{bank}}", "note": "訂閱", "currency": "TWD"}, save: map[string]string{"recurring": "id"}},
		{name: "修改固定收支", method: "PUT", path: "/api/recurring/{{recurring}}", body: fields{"type": "expense", "amount": 420, "frequency": "monthly", "startDate": "2030-01-31", "categoryId": "{{category}}", "accountId": "{{bank}}", "note": "訂閱", "currency": "TWD"}},
		{name: "切換固定收支（App 送的是 POST）", method: "POST", path: "/api/recurring/{{recurring}}/toggle"},
		{name: "固定收支清單", method: "GET", path: "/api/recurring"},
		{name: "刪除固定收支", method: "DELETE", path: "/api/recurring/{{recurring}}"},
		{name: "刪除不存在的交易", method: "DELETE", path: "/api/transactions/missing"},
		{name: "刪除離線交易", method: "DELETE", path: "/api/transactions/{{draft}}"},
		{name: "不存在的發票", method: "GET", path: "/api/invoices/missing"},
		{name: "調整不存在的發票品項", method: "PATCH", path: "/api/invoices/missing", body: fields{"itemCategories": []fields{{"id": "x", "categoryId": nil}}}},
	})
	// 沒有 Origin 的寫入會被當成跨站請求，見 _headers() 的說明。
	h := p.appHeaders("/api/categories", true)
	h.Del("Origin")
	p.raw("帶 Cookie 但沒有 Origin 的寫入", "POST", "/api/categories", h, strings.NewReader(`{"name":"x","type":"expense"}`))
}

// photos 依 Dart 的 http 套件產生 multipart：標頭小寫，檔名照原樣放在引號裡。
func (p *phone) photos() {
	const path = "/api/transactions/{{tx}}/attachments"
	upload := func(name string, files map[string][]byte, order []string, kind string) map[string]any {
		boundary := "dart-http-boundary-" + strings.Repeat("a", 51)
		var b bytes.Buffer
		for _, file := range order {
			fmt.Fprintf(&b, "--%s\r\ncontent-type: %s\r\ncontent-disposition: form-data; name=\"photos\"; filename=\"%s\"\r\n\r\n", boundary, kind, file)
			b.Write(files[file])
			b.WriteString("\r\n")
		}
		fmt.Fprintf(&b, "--%s--\r\n", boundary)
		h := p.appHeaders(path, false)
		h.Set("Content-Type", "multipart/form-data; boundary="+boundary)
		_, content, _ := p.raw(name, "POST", path, h, &b)
		var out map[string]any
		decodeInto(content, &out)
		return out
	}
	picture := samplePNG()
	out := upload("上傳兩張照片", map[string][]byte{"IMG_0001.png": picture, "收據 2.png": picture}, []string{"IMG_0001.png", "收據 2.png"}, "image/png")
	list, _ := out["attachments"].([]any)
	p.l.check(len(list) == 2, "%s 上傳兩張照片後得到 %d 張", p.label, len(list))
	first, _ := list[0].(map[string]any)
	p.save("photo", first, "id")
	upload("上傳不是圖片的檔案", map[string][]byte{"a.jpg": []byte("not an image")}, []string{"a.jpg"}, "image/jpeg")
	p.send("照片清單", "GET", path, nil)
	status, content, _ := p.raw("開啟照片", "GET", path+"/{{photo}}/file", p.appHeaders(path, false), nil)
	p.l.check(status == 200 && bytes.Equal(content, picture), "%s 開啟的照片和上傳的不同", p.label)
	p.send("收據辨識（沒有設定）", "POST", "/api/transactions/receipt-ocr", fields{"imageBase64": base64.StdEncoding.EncodeToString(picture), "mimeType": "image/png"})
	p.send("刪除照片", "DELETE", path+"/{{photo}}", nil)
	p.send("刪除交易與剩下的照片", "DELETE", "/api/transactions/{{tx}}", nil)
}

func (p *phone) investments() {
	p.run([]step{
		{name: "新增股票", method: "POST", path: "/api/stocks", body: fields{"symbol": "2330", "name": "合成", "market": "TW", "stockType": "stock"}, save: map[string]string{"stock": "id"}},
		{name: "買進", method: "POST", path: "/api/stock-transactions", body: fields{"stockId": "{{stock}}", "type": "buy", "shares": 1000, "price": 600.5, "fee": 855, "tax": 0, "date": "2026-10-01", "accountId": "{{bank}}", "note": ""}, save: map[string]string{"buy": "id"}},
		{name: "賣出", method: "POST", path: "/api/stock-transactions", body: fields{"stockId": "{{stock}}", "type": "sell", "shares": 300, "price": 650, "date": "2026-11-02", "accountId": "{{bank}}", "note": ""}},
		{name: "賣超", method: "POST", path: "/api/stock-transactions", body: fields{"stockId": "{{stock}}", "type": "sell", "shares": 9000, "price": 650, "date": "2026-11-03"}},
		{name: "修改買進", method: "PUT", path: "/api/stock-transactions/{{buy}}", body: fields{"stockId": "{{stock}}", "type": "buy", "shares": 1100, "price": 600.5, "fee": 900, "tax": 0, "date": "2026-10-01", "accountId": "{{bank}}", "note": "改"}},
		{name: "更新現價", method: "POST", path: "/api/stocks/batch-price", body: fields{"updates": []fields{{"stockId": "{{stock}}", "currentPrice": 700.25}}}},
		{name: "持股", method: "GET", path: "/api/stocks"},
		{name: "修改股票", method: "PUT", path: "/api/stocks/{{stock}}", body: fields{"name": "合成二", "stockType": "etf"}},
		{name: "股票交易清單", method: "GET", path: "/api/stock-transactions"},
		{name: "新增股利", method: "POST", path: "/api/stock-dividends", body: fields{"stockId": "{{stock}}", "date": "2026-11-20", "cashDividend": 3500, "stockDividendShares": 0, "accountId": "{{bank}}", "note": ""}, save: map[string]string{"dividend": "id"}},
		{name: "修改股利", method: "PUT", path: "/api/stock-dividends/{{dividend}}", body: fields{"stockId": "{{stock}}", "date": "2026-11-20", "cashDividend": 3600, "stockDividendShares": 0, "accountId": "{{bank}}", "note": ""}},
		{name: "股利清單", method: "GET", path: "/api/stock-dividends"},
		{name: "刪除股利", method: "DELETE", path: "/api/stock-dividends/{{dividend}}"},
		{name: "已實現損益", method: "GET", path: "/api/stock-realized"},
		{name: "股票設定", method: "GET", path: "/api/stock-settings"},
		{name: "修改股票設定", method: "PUT", path: "/api/stock-settings", body: fields{"feeRate": 0.001425, "feeDiscount": 0.6, "feeMinLot": 20, "feeMinOdd": 1}},
		{name: "新增定期定額", method: "POST", path: "/api/stock-recurring", body: fields{"stockId": "{{stock}}", "amount": 3000, "frequency": "monthly", "startDate": "2030-01-31", "accountId": "{{bank}}", "note": ""}, save: map[string]string{"plan": "id"}},
		{name: "修改定期定額", method: "PUT", path: "/api/stock-recurring/{{plan}}", body: fields{"stockId": "{{stock}}", "amount": 5000, "frequency": "monthly", "startDate": "2030-01-31", "accountId": "{{bank}}", "note": ""}},
		{name: "切換定期定額", method: "PATCH", path: "/api/stock-recurring/{{plan}}/toggle"},
		{name: "定期定額清單", method: "GET", path: "/api/stock-recurring"},
		{name: "立即處理定期定額", method: "POST", path: "/api/stock-recurring/process"},
		{name: "刪除定期定額", method: "DELETE", path: "/api/stock-recurring/{{plan}}"},
		{name: "匯率", method: "GET", path: "/api/exchange-rates"},
	})
}

func (p *phone) ledgers() {
	p.run([]step{
		{name: "帳本清單", method: "GET", path: "/api/ledgers"},
		{name: "新增共用帳本", method: "POST", path: "/api/ledgers", body: fields{"name": "家用"}, save: map[string]string{"ledger": "id"}},
		{name: "帳本成員", method: "GET", path: "/api/ledgers/{{ledger}}/members"},
		{name: "邀請碼無效", method: "POST", path: "/api/ledgers/invitations/accept", body: fields{"token": "invalid"}},
		{name: "擁有者不能離開", method: "POST", path: "/api/ledgers/{{ledger}}/leave"},
	})
	p.ledger = p.saved["ledger"]
	p.run([]step{
		{name: "切換到共用帳本：帳戶", method: "GET", path: "/api/accounts"},
		{name: "切換到共用帳本：新增帳戶", method: "POST", path: "/api/accounts", body: fields{"name": "家用戶", "category": "cash", "currency": "TWD", "initialBalance": 100}},
		{name: "切換到共用帳本：新增交易", method: "POST", path: "/api/transactions", body: fields{"type": "income", "amount": 900, "currency": "TWD", "date": "2026-12-06", "note": "共用"}},
		{name: "切換到共用帳本：儀表板", method: "GET", path: "/api/dashboard?yearMonth=2026-12"},
	})
	p.ledger = "missing"
	p.send("帳本已經不是成員", "GET", "/api/accounts", nil)
	p.ledger = ""
	p.send("回到個人帳本", "GET", "/api/transactions?limit=100&sort=date_desc&page=1", nil)
}

func (p *phone) settings() {
	p.send("更新紀錄", "GET", "/api/changelog", nil)
	p.send("更新紀錄（重新整理）", "GET", "/api/changelog?refresh=1", nil)
	p.send("網頁下載 App 的版本（沒有設定 S3）", "GET", "/api/app/version", nil)
	p.run([]step{
		{name: "修改顯示名稱", method: "PUT", path: "/api/account/settings/display-name", body: fields{"displayName": "手機使用者"}},
		{name: "預設幣別", method: "GET", path: "/api/user/settings/default-currency"},
		{name: "修改預設幣別", method: "PUT", path: "/api/user/settings/default-currency", body: fields{"defaultCurrency": "USD"}},
		{name: "改回預設幣別", method: "PUT", path: "/api/user/settings/default-currency", body: fields{"defaultCurrency": "TWD"}},
		{name: "常用幣別", method: "GET", path: "/api/user/settings/pinned-currencies"},
		{name: "修改常用幣別", method: "PUT", path: "/api/user/settings/pinned-currencies", body: fields{"pinnedCurrencies": []string{"USD", "JPY"}}},
		{name: "登入紀錄", method: "GET", path: "/api/user/login-audit"},
		{name: "Passkey 清單", method: "GET", path: "/api/account/passkeys"},
		{name: "撤銷不存在的裝置", method: "DELETE", path: "/api/account/sessions/missing"},
		{name: "新增報表排程", method: "POST", path: "/api/user/report-schedules", body: fields{"freq": "daily", "hour": 9, "minute": 0, "notifyEmail": true, "enabled": false}},
		{name: "報表排程", method: "GET", path: "/api/user/report-schedules"},
	})
}

// widget 是 Android 桌面小工具在背景送出的請求，沒有 Origin 與裝置識別碼，參數也和 App 不同。
func (p *phone) widget() {
	p.raw("Android 桌面小工具", "GET", "/api/dashboard?ym=2026-12", http.Header{"Accept": {"application/json"}, "Cookie": {p.cookie}, "User-Agent": {"AssetPilotApp (Android Widget)"}}, nil)
	p.raw("Android 桌面小工具：登入過期", "GET", "/api/dashboard?ym=2026-12", http.Header{"Accept": {"application/json"}, "Cookie": {"authToken=expired"}, "User-Agent": {"AssetPilotApp (Android Widget)"}}, nil)
}

// noticeTime 是剛收到的通知。超過 7 天的不會辨識，不能寫死日期；兩個版本要用同一個時間。
var noticeTime = time.Now().Add(-time.Hour).UTC().Format(time.RFC3339)

// notifications 是 iPhone 在背景擷取付款通知的流程，見 NotificationCaptureService.swift。
func (p *phone) notifications() {
	p.send("通知擷取的設定", "GET", "/api/app/notification-capture", nil)
	p.send("通知擷取：同意的版本不符", "PUT", "/api/app/notification-capture", fields{"revision": "old"})
	granted := p.send("通知擷取：同意", "PUT", "/api/app/notification-capture", fields{"revision": "r1"})
	p.save("capture", granted, "token")
	submit := func(name, token string, notice fields) {
		h := http.Header{"Content-Type": {"application/json"}, "Authorization": {"Bearer " + token}, "Accept": {"*/*"}, "User-Agent": {"Runner/1 CFNetwork/1568 Darwin/24.0.0"}}
		p.raw(name, "POST", "/api/app/notification-capture/parse", h, bytes.NewReader(encode(p.l, notice)))
	}
	notice := fields{"sourceId": "line-pay", "title": "LINE Pay", "subtitle": "", "body": "付款完成 NT$75 測試商店", "receivedAt": noticeTime}
	submit("背景通知：付款", p.saved["capture"], notice)
	submit("背景通知：憑證無效", "ap_notice_invalid", notice)
	submit("背景通知：格式錯誤", p.saved["capture"], fields{"title": 1})
	p.send("通知擷取：停用", "DELETE", "/api/app/notification-capture", nil)
	submit("背景通知：停用之後", p.saved["capture"], notice)
}

func (p *phone) admin() {
	p.run([]step{
		{name: "管理：系統設定", method: "GET", path: "/api/admin/system-settings"},
		{name: "管理：修改系統設定", method: "PUT", path: "/api/admin/system-settings", body: fields{"publicRegistration": false}},
		{name: "管理：使用者", method: "GET", path: "/api/admin/users"},
		{name: "管理：登入稽核", method: "GET", path: "/api/admin/login-audit?scope=all"},
		{name: "管理：壓縮照片", method: "POST", path: "/api/admin/transaction-photos/compress"},
		{name: "管理：加密照片", method: "POST", path: "/api/admin/transaction-photos/encrypt"},
	})
}
