package store

import (
	"cmp"
	"errors"
	"math"
	"net/url"
	"strconv"
	"strings"

	"github.com/es94111/AssetPilot/server/internal/config"
)

// errURL 不附上原因：url.Parse 的錯誤會帶出整條連線字串，裡面有密碼。
var errURL = errors.New("連線字串格式錯誤")

// urlParams 是 node-postgres 會用到的查詢參數，其餘都要拿掉。
//
// node-postgres 不理會不認得的參數，例如 Prisma 的 schema、connection_limit；
// pgx 會把它們當成執行期參數送出，PostgreSQL 就會拒絕連線。
var urlParams = map[string]bool{
	"host": true, "port": true, "user": true, "password": true,
	"sslmode": true, "sslrootcert": true, "sslcert": true, "sslkey": true, "sslpassword": true, "sslnegotiation": true,
	"application_name": true, "options": true, "replication": true,
	"statement_timeout": true, "lock_timeout": true, "idle_in_transaction_session_timeout": true,
}

// NormalizeURL 把 Node 版接受的連線字串轉成 pgx 能用、且安全程度相同的版本。
//
// 重點：node-postgres 目前把 sslmode 的 prefer／require／verify-ca 都當成
// verify-full（會檢查憑證）；pgx 照 libpq 標準，require 不檢查憑證。
// 直接沿用字串會悄悄降低安全性，因此在這裡明確改成 verify-full。
func NormalizeURL(raw string) (dsn string, transactionPooler bool, err error) {
	return normalizeURL(raw, config.FromOS())
}

func normalizeURL(raw string, env config.Env) (dsn string, transactionPooler bool, err error) {
	raw = strings.TrimSpace(raw)
	if strings.HasPrefix(raw, "/") {
		// node-postgres 的 Unix socket 簡寫：「目錄 資料庫」。
		dir, database, _ := strings.Cut(raw, " ")
		u := url.URL{Scheme: "postgres", Path: "/" + database, RawQuery: encodeQuery(url.Values{"host": {dir}, "sslmode": {"disable"}})}
		return u.String(), false, nil
	}
	u, err := url.Parse(escapeUserinfo(raw))
	if err != nil || (u.Scheme != "postgres" && u.Scheme != "postgresql") {
		return "", false, errURL
	}
	all := u.Query()
	q := url.Values{}
	for name, values := range all {
		if urlParams[name] {
			q.Set(name, values[len(values)-1]) // 重複的參數以最後一個為準，pgx 則取第一個
		}
	}
	last := func(name string) string {
		values := all[name]
		if len(values) == 0 {
			return ""
		}
		return values[len(values)-1]
	}

	host := cmp.Or(q.Get("host"), u.Hostname(), env.Get("PGHOST"), "localhost")
	if u.Hostname() == "" {
		q.Set("host", host) // 不指定時 pgx 會先找本機 socket，node-postgres 固定用 localhost
	}
	port := cmp.Or(q.Get("port"), u.Port(), env.Get("PGPORT"), "5432")
	domain := strings.TrimSuffix(strings.ToLower(host), ".")
	pooler := strings.HasSuffix(domain, ".pooler.supabase.com")
	supabase := pooler || strings.HasSuffix(domain, ".supabase.co")

	mode := last("sslmode")
	if mode == "" && supabase {
		mode = "require"
	}
	q.Set("sslmode", tlsMode(mode, last, env))
	if q.Get("sslmode") == "require" && last("uselibpqcompat") != "true" {
		q.Del("sslrootcert") // 指定 no-verify 就是不檢查；留著憑證檔，pgx 會改成 verify-ca
	}
	u.RawQuery = encodeQuery(q)
	return u.String(), pooler && port == "6543", nil
}

// encodeQuery 把空格寫成 %20。pgx 和 libpq 一樣，不會把 + 還原成空格。
func encodeQuery(q url.Values) string { return strings.ReplaceAll(q.Encode(), "+", "%20") }

// tlsMode 對應 pg-connection-string 的 ssl 判斷，回傳 pgx 的 sslmode。
func tlsMode(mode string, param func(string) string, env config.Env) string {
	if mode != "" {
		if param("uselibpqcompat") == "true" {
			switch mode {
			case "disable", "require", "verify-ca":
				return mode
			case "prefer":
				return "require" // node-postgres 不會退回未加密的連線
			}
			return "verify-full"
		}
		switch mode {
		case "disable":
			return mode
		case "no-verify":
			return "require" // pgx 的 require 等於不檢查憑證
		}
		return "verify-full"
	}
	if param("sslrootcert") != "" || param("sslcert") != "" || param("sslkey") != "" {
		return "verify-full"
	}
	switch param("ssl") {
	case "":
	case "0":
		return "disable"
	case "no-verify":
		return "require"
	default:
		return "verify-full"
	}
	if param("sslnegotiation") == "direct" {
		return "verify-full"
	}
	switch env.Get("PGSSLMODE") {
	case "prefer", "require", "verify-ca", "verify-full":
		return "verify-full"
	case "no-verify":
		return "require"
	}
	return "disable" // node-postgres 沒寫就不加密
}

// escapeUserinfo 編碼帳號密碼裡的特殊字元。瀏覽器規格的 URL 解析（Node）收得下
// 密碼中的 ^ 或單獨的 %，Go 會直接判定格式錯誤。
func escapeUserinfo(raw string) string {
	start := strings.Index(raw, "://") + len("://")
	if start < len("://") {
		return raw
	}
	end := len(raw)
	if i := strings.IndexAny(raw[start:], "/?#"); i >= 0 {
		end = start + i
	}
	at := strings.LastIndexByte(raw[start:end], '@')
	if at < 0 {
		return raw
	}
	info := raw[start : start+at]
	var b strings.Builder
	for i := range len(info) {
		c := info[i]
		valid := c >= 'a' && c <= 'z' || c >= 'A' && c <= 'Z' || c >= '0' && c <= '9' || strings.IndexByte("-._~!$&'()*+,;=:", c) >= 0
		if c == '%' && i+2 < len(info) {
			_, err := strconv.ParseUint(info[i+1:i+3], 16, 8)
			valid = err == nil
		}
		if valid {
			b.WriteByte(c)
		} else {
			b.WriteByte('%')
			b.WriteByte("0123456789ABCDEF"[c>>4])
			b.WriteByte("0123456789ABCDEF"[c&15])
		}
	}
	return raw[:start] + b.String() + raw[start+at:]
}

// IsTransactionPooler 對應 isSupabaseTransactionPooler。這種連線每個交易可能換一個
// 後端，不能用來持有工作階段鎖或匯出快照。
func IsTransactionPooler(host string, port uint16) bool {
	return port == 6543 && strings.HasSuffix(strings.TrimSuffix(strings.ToLower(host), "."), ".pooler.supabase.com")
}

// TLSFiles 對應 postgresTlsFiles，列出連線字串引用的憑證檔，備份時要一起保存。
func TLSFiles(raw string) []string {
	params := connParams(raw)
	var files []string
	for _, name := range []string{"sslrootcert", "sslcert", "sslkey", "sslcrl"} {
		if params[name] != "" {
			files = append(files, params[name])
		}
	}
	return files
}

// connParams 對應 postgresConnectionOptions。
func connParams(raw string) map[string]string {
	params := map[string]string{}
	_, query, found := strings.Cut(raw, "?")
	if !found || strings.HasPrefix(raw, "/") {
		return params
	}
	query, _, _ = strings.Cut(query, "#")
	values, _ := url.ParseQuery(query)
	for name, v := range values {
		params[name] = v[len(v)-1]
	}
	return params
}

// positiveInt 對應 Number.parseInt(value, 10) 後只接受正數；其他內容回傳 0。
func positiveInt(value string) int32 {
	value = strings.TrimPrefix(strings.TrimSpace(value), "+")
	end := 0
	for end < len(value) && value[end] >= '0' && value[end] <= '9' {
		end++
	}
	n, err := strconv.ParseInt(value[:end], 10, 32)
	if errors.Is(err, strconv.ErrRange) {
		return math.MaxInt32
	}
	return int32(n)
}
