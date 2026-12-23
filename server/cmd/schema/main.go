// Command schema 檢查 db/ 的結構檔沒有和 Node 脫節，不放進映像。
//
//	go run ./cmd/schema fingerprint > db/schema.fingerprint   由 schema.sql 重新產生指紋
//	go run ./cmd/schema drift                                 和現行 Node 的 initDB() 逐項比對
//
// 只使用 TEST_DATABASE_URL 指定的測試伺服器，在上面建立拋棄式資料庫，結束就刪除。
package main

import (
	"context"
	"errors"
	"fmt"
	"io"
	"net/url"
	"os"
	"os/exec"
	"path/filepath"
	"regexp"
	"strings"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/db"
	"github.com/es94111/AssetPilot/server/internal/ids"
	"github.com/es94111/AssetPilot/server/internal/store"
)

var allowed = regexp.MustCompile(`^/[a-zA-Z0-9_]+_(test|e2e)$`)

func main() {
	ctx, cancel := context.WithTimeout(context.Background(), 5*time.Minute)
	defer cancel()
	if err := run(ctx, os.Args[1:], os.Stdout); err != nil {
		fmt.Fprintln(os.Stderr, err)
		cancel()
		os.Exit(1) //nolint:gocritic // 已經先呼叫 cancel
	}
}

func run(ctx context.Context, args []string, out io.Writer) error {
	base, err := url.Parse(os.Getenv("TEST_DATABASE_URL"))
	if err != nil || (base.Scheme != "postgres" && base.Scheme != "postgresql") || base.Hostname() == "" || !allowed.MatchString(base.Path) || base.RawQuery != "" {
		return errors.New("請提供 TEST_DATABASE_URL，僅限無查詢參數且名稱以 _test 或 _e2e 結尾的隔離測試庫")
	}
	switch strings.Join(args, " ") {
	case "fingerprint":
		return withDatabase(ctx, base, func(conn *pgx.Conn, _ string) error {
			if err := loadSchema(ctx, conn); err != nil {
				return err
			}
			objects, err := store.SchemaObjects(ctx, conn)
			if err != nil {
				return err
			}
			_, err = io.WriteString(out, store.SchemaFingerprint(objects))
			return err
		})
	case "drift":
		return drift(ctx, base, out)
	}
	return errors.New("用法：go run ./cmd/schema fingerprint｜drift")
}

func drift(ctx context.Context, base *url.URL, out io.Writer) error {
	return withDatabase(ctx, base, func(node *pgx.Conn, nodeURL string) error {
		if err := initNode(ctx, nodeURL); err != nil {
			return err
		}
		return withDatabase(ctx, base, func(file *pgx.Conn, _ string) error {
			if err := loadSchema(ctx, file); err != nil {
				return err
			}
			differences, count, err := compare(ctx, node, file)
			if err != nil {
				return err
			}
			if len(differences) > 0 {
				return fmt.Errorf("db/schema.sql、db/seed.sql 與 Node 的 initDB() 有 %d 處不同：\n%s", len(differences), strings.Join(differences, "\n"))
			}
			_, err = fmt.Fprintf(out, "db/schema.sql、db/seed.sql 與 Node 的 initDB() 相同，共比對 %d 項\n", count)
			return err
		})
	})
}

// initNode 只傳入必要的環境變數，不會帶到開發者電腦上的設定。
func initNode(ctx context.Context, databaseURL string) error {
	dir, err := os.MkdirTemp("", "assetpilot-schema-")
	if err != nil {
		return err
	}
	defer func() { _ = os.RemoveAll(dir) }()
	root, err := repositoryRoot()
	if err != nil {
		return err
	}
	cmd := exec.CommandContext(ctx, "node", "--experimental-transform-types", "--import", "./tests/setup/register.mjs", "server/testdata/init-db.mjs")
	cmd.Dir = root
	cmd.Env = []string{
		"PATH=" + os.Getenv("PATH"), "HOME=" + dir, "ENV_PATH=" + filepath.Join(dir, ".env"),
		"DATABASE_URL=" + databaseURL, "NODE_NO_WARNINGS=1",
	}
	if output, err := cmd.CombinedOutput(); err != nil {
		return fmt.Errorf("node 的 initDB() 執行失敗: %w\n%s", err, output)
	}
	return nil
}

func repositoryRoot() (string, error) {
	dir, err := os.Getwd()
	if err != nil {
		return "", err
	}
	for {
		if _, err := os.Stat(filepath.Join(dir, "server", "testdata", "init-db.mjs")); err == nil {
			return dir, nil
		}
		parent := filepath.Dir(dir)
		if parent == dir {
			return "", errors.New("請在 AssetPilot 的工作樹內執行")
		}
		dir = parent
	}
}

func withDatabase(ctx context.Context, base *url.URL, fn func(conn *pgx.Conn, databaseURL string) error) (err error) {
	admin, err := pgx.Connect(ctx, base.String())
	if err != nil {
		return err
	}
	name := pgx.Identifier{"ap_schema_" + ids.New() + "_test"}
	defer func() {
		// 逾時或中斷後仍要清掉資料庫。
		cleanup, cancel := context.WithTimeout(context.WithoutCancel(ctx), 30*time.Second)
		defer cancel()
		// nosemgrep: go.lang.security.audit.sqli.pgx-sqli.pgx-sqli -- 名稱由程式產生並經過 Sanitize，只用在測試
		_, dropErr := admin.Exec(cleanup, "DROP DATABASE IF EXISTS "+name.Sanitize()+" WITH (FORCE)")
		err = errors.Join(err, dropErr, admin.Close(cleanup))
	}()
	// nosemgrep: go.lang.security.audit.sqli.pgx-sqli.pgx-sqli -- 名稱由程式產生並經過 Sanitize，只用在測試
	if _, err := admin.Exec(ctx, "CREATE DATABASE "+name.Sanitize()+" TEMPLATE template0"); err != nil {
		return err
	}
	u := *base
	u.Path = "/" + name[0]
	conn, err := pgx.Connect(ctx, u.String())
	if err != nil {
		return err
	}
	defer func() { err = errors.Join(err, conn.Close(context.WithoutCancel(ctx))) }()
	return fn(conn, u.String())
}

func loadSchema(ctx context.Context, conn *pgx.Conn) error {
	for _, sql := range []string{db.Schema, db.Seed} {
		if _, err := conn.PgConn().Exec(ctx, sql).ReadAll(); err != nil {
			return err
		}
	}
	return nil
}
