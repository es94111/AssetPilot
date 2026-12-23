package backup

import (
	"bufio"
	"errors"
	"maps"
	"strings"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/golden"
	"github.com/es94111/AssetPilot/server/internal/jsin"
)

func checkSQL(sql string, chunk int) error {
	c := newChecker(nil)
	for p := []byte(sql); len(p) > 0; {
		n := min(chunk, len(p))
		if _, err := c.Write(p[:n]); err != nil {
			return err
		}
		p = p[n:]
	}
	return c.finish()
}

// 核對 assertRestorableBackupSql：Node 匯出的格式都要接受，Node 拒絕的一定也拒絕。
// 切成不同大小餵入時結果要相同。Go 比較嚴格，Node 接受的手寫內容可以拒絕。
func TestNodeRestoreGrammar(t *testing.T) {
	t.Parallel()
	const strict = "備份檔包含不符合預期格式的 SQL 陳述式，已拒絕還原"
	accepted := 0
	for _, c := range golden.Load[struct {
		SQL    string `json:"sql"`
		Header bool   `json:"header"`
		Error  string `json:"error"`
	}](t, "backup-sql") {
		if got, err := hasBackupHeader(bufio.NewReader(strings.NewReader(c.SQL))); err != nil || got != c.Header {
			t.Fatalf("檔頭判斷 %t %v：%q", got, err, c.SQL)
		}
		first := ""
		for i, chunk := range []int{len(c.SQL), 1, 7} {
			got := ""
			if err := checkSQL(c.SQL, chunk); err != nil {
				got = err.Error()
			}
			if i == 0 {
				first = got
			}
			if got != first || got != c.Error && got != strict {
				t.Fatalf("每次 %d 位元組：得到 %q，Node 是 %q\n%s", chunk, got, c.Error, c.SQL)
			}
		}
		if first == "" {
			accepted++
		}
	}
	if accepted < 500 {
		t.Errorf("只有 %d 筆是合格的備份，測不出誤擋", accepted)
	}
}

func TestStatementLimit(t *testing.T) {
	t.Parallel()
	sql := func(n int) string { return backupHeader + "\nBEGIN;" + strings.Repeat(";", n) + "COMMIT;" }
	if err := checkSQL(sql(maxRestoreStatements-2), 4096); err != nil {
		t.Error("剛好 50 萬條應接受：", err)
	}
	var limit *LimitError
	if err := checkSQL(sql(maxRestoreStatements-1), 4096); !errors.As(err, &limit) || limit.Limit != "statements" {
		t.Error("超過 50 萬條應拒絕：", err)
	}
}

func TestNodeResticPolicy(t *testing.T) {
	t.Parallel()
	for _, c := range golden.Load[struct {
		Input jsin.Body       `json:"input"`
		Out   *resticSettings `json:"out"`
	}](t, "restic-settings") {
		if got, ok := parseResticSettings(c.Input); ok != (c.Out != nil) || ok && got != *c.Out {
			t.Fatalf("%v：得到 %+v %t，應為 %+v", c.Input, got, ok, c.Out)
		}
	}
	for _, c := range golden.Load[struct {
		Now      int64 `json:"now"`
		Interval int64 `json:"interval"`
		Current  int64 `json:"current"`
		Next     int64 `json:"next"`
	}](t, "restic-window") {
		if current, next := resticWindow(c.Now, c.Interval); current != c.Current || next != c.Next {
			t.Fatalf("%+v：得到 %d、%d", c, current, next)
		}
	}
}

func TestNodeDotenv(t *testing.T) {
	t.Parallel()
	for _, c := range golden.Load[struct {
		Text string            `json:"text"`
		Out  map[string]string `json:"out"`
	}](t, "dotenv") {
		if got := parseDotenv(c.Text); !maps.Equal(got, c.Out) && (len(got) > 0 || len(c.Out) > 0) {
			t.Fatalf("%q\n得到 %q\n應為 %q", c.Text, got, c.Out)
		}
	}
}
