package store

import (
	"net/url"
	"os"
	"strings"
)

// NormalizeURL 把 Node 版接受的連線字串轉成 pgx 能用、且安全程度相同的版本。
//
// 重點：node-postgres 目前把 sslmode 的 prefer／require／verify-ca 都當成
// verify-full（會檢查憑證）；pgx 照 libpq 標準，require 不檢查憑證。
// 直接沿用字串會悄悄降低安全性，因此在這裡明確改成 verify-full。
func NormalizeURL(raw string) (dsn string, transactionPooler bool, err error) {
	u, err := url.Parse(raw)
	if err != nil {
		return "", false, err
	}
	q := u.Query()
	for k := range q {
		if strings.EqualFold(k, "pgbouncer") {
			q.Del(k)
		}
	}
	host := strings.ToLower(strings.TrimSuffix(u.Hostname(), "."))
	pooler := strings.HasSuffix(host, ".pooler.supabase.com")
	supabase := pooler || strings.HasSuffix(host, ".supabase.co")

	compat := q.Get("uselibpqcompat") == "true"
	q.Del("uselibpqcompat")
	mode := q.Get("sslmode")
	if mode == "" && supabase {
		mode = "verify-full"
	} else if mode == "" {
		mode = os.Getenv("PGSSLMODE")
	}
	q.Set("sslmode", mode)
	switch {
	case mode == "":
		q.Set("sslmode", "disable") // node-postgres 沒寫就不加密
	case mode == "no-verify":
		q.Set("sslmode", "require") // pgx 的 require 等於不檢查憑證
	case !compat && (mode == "prefer" || mode == "require" || mode == "verify-ca"):
		q.Set("sslmode", "verify-full")
	}
	u.RawQuery = q.Encode()
	return u.String(), pooler && u.Port() == "6543", nil
}
