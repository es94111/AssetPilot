// Command testkit 為自動化測試建立帳號與資料，對應 tests/e2e/support/testUser.ts。
// 結果以 JSON 輸出到標準輸出。只接受名稱以 _test 或 _e2e 結尾的資料庫，不放進映像。
//
//	testkit create-user [-display-name 名稱]
//	testkit seed-category -user ID -name 名稱 [-type expense|income] [-parent ID]
//	testkit seed-stock -user ID [-symbol 2330] [-name 台積電] [-market TW]
//	testkit seed-transactions -user ID < 交易陣列.json
//	testkit login -user ID            再登入一次
//	testkit age-logins -user ID       讓所有登入看起來是十分鐘以前
//	testkit count-passkeys -user ID
//	testkit cleanup -user ID
package main

import (
	"context"
	"encoding/json/jsontext"
	"encoding/json/v2"
	"errors"
	"flag"
	"fmt"
	"io"
	"net/url"
	"os"
	"regexp"
	"time"

	"github.com/es94111/AssetPilot/server/internal/config"
	"github.com/es94111/AssetPilot/server/internal/store"
)

const usage = "用法：testkit create-user|seed-category|seed-stock|seed-transactions|login|age-logins|count-passkeys|cleanup [參數]"

func main() {
	ctx, cancel := context.WithTimeout(context.Background(), time.Minute)
	defer cancel()
	if err := run(ctx, config.FromOS(), os.Args[1:], os.Stdin, os.Stdout); err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}
}

func run(ctx context.Context, env config.Env, args []string, in io.Reader, out io.Writer) error {
	if len(args) == 0 {
		return errors.New(usage)
	}
	flags := flag.NewFlagSet(args[0], flag.ContinueOnError)
	flags.SetOutput(io.Discard)
	database := flags.String("database-url", env.Get("TEST_DATABASE_URL"), "測試資料庫")
	var user string
	var action func(*kit) (any, error)
	needUser := func() { flags.StringVar(&user, "user", "", "使用者 ID") }
	switch args[0] {
	case "create-user":
		name := flags.String("display-name", "", "顯示名稱")
		action = func(k *kit) (any, error) { return k.createUser(ctx, *name) }
	case "seed-category":
		needUser()
		var c category
		flags.StringVar(&c.Name, "name", "", "名稱")
		flags.StringVar(&c.Type, "type", "expense", "expense 或 income")
		flags.StringVar(&c.ParentID, "parent", "", "上層分類 ID")
		action = func(k *kit) (any, error) { return k.seedCategory(ctx, user, c) }
	case "seed-stock":
		needUser()
		var s stock
		flags.StringVar(&s.Symbol, "symbol", "", "代號")
		flags.StringVar(&s.Name, "name", "", "名稱")
		flags.StringVar(&s.Market, "market", "", "TW 或 US")
		action = func(k *kit) (any, error) { return k.seedStock(ctx, user, s) }
	case "seed-transactions":
		needUser()
		action = func(k *kit) (any, error) {
			var list []transaction
			if err := json.UnmarshalRead(in, &list, json.RejectUnknownMembers(true)); err != nil {
				return nil, fmt.Errorf("標準輸入要是交易的 JSON 陣列: %w", err)
			}
			return k.seedTransactions(ctx, user, list)
		}
	case "login":
		needUser()
		action = func(k *kit) (any, error) { return k.login(ctx, user) }
	case "age-logins":
		needUser()
		action = func(k *kit) (any, error) { return k.ageLogins(ctx, user) }
	case "count-passkeys":
		needUser()
		action = func(k *kit) (any, error) { return k.countPasskeys(ctx, user) }
	case "cleanup":
		needUser()
		action = func(k *kit) (any, error) { return k.cleanup(ctx, user) }
	default:
		return errors.New(usage)
	}
	if err := flags.Parse(args[1:]); err != nil {
		return fmt.Errorf("%w\n%s", err, usage)
	}
	if flags.NArg() > 0 {
		return fmt.Errorf("無法辨識 %q\n%s", flags.Arg(0), usage)
	}
	if args[0] != "create-user" && user == "" {
		return errors.New("缺少 -user")
	}
	s, err := open(ctx, *database)
	if err != nil {
		return err
	}
	defer s.Pool.Close()
	result, err := action(&kit{store: s, env: env, now: time.Now})
	if err != nil {
		return err
	}
	return json.MarshalWrite(out, result, jsontext.Multiline(false))
}

var allowed = regexp.MustCompile(`^/([a-zA-Z0-9_]+_(?:test|e2e))$`)

// open 只連測試庫。查詢參數可以改寫主機和資料庫名稱（例如 ?dbname=），所以一律拒絕。
func open(ctx context.Context, raw string) (*store.Store, error) {
	u, err := url.Parse(raw)
	if err != nil || (u.Scheme != "postgres" && u.Scheme != "postgresql") || u.Hostname() == "" ||
		u.RawQuery != "" || u.Fragment != "" || !allowed.MatchString(u.Path) {
		return nil, errors.New("請用 TEST_DATABASE_URL 或 -database-url 指定名稱以 _test 或 _e2e 結尾、沒有查詢參數的測試資料庫")
	}
	s, err := store.Open(ctx, raw, 2)
	if err != nil {
		return nil, err
	}
	var name string
	if err = s.Pool.QueryRow(ctx, "SELECT current_database()").Scan(&name); err == nil && "/"+name != u.Path {
		err = errors.New("連到的資料庫和指定的名稱不同")
	}
	if err != nil {
		s.Pool.Close()
		return nil, err
	}
	return s, nil
}
