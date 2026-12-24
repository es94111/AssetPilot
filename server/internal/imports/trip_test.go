package imports

import (
	"encoding/json"
	"regexp"
	"strings"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/audit"
	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/export"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/jsin"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testapi"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

var webQuote = regexp.MustCompile(`^'('*[\t\r\n]*[=+\-@])`)

// webRows 照 lib/csvRows.ts 的 parseCsv 解析，得到網頁匯入時送出的內容。
func webRows(text string) []map[string]string {
	text = strings.NewReplacer("\r\n", "\n", "\r", "\n").Replace(strings.TrimPrefix(text, "\ufeff"))
	var rows [][]string
	var cells []string
	var cell strings.Builder
	quoted, filled := false, false
	endRow := func() {
		cells = append(cells, cell.String())
		cell.Reset()
		if filled {
			for i, c := range cells {
				cells[i] = webQuote.ReplaceAllString(jsin.Trim(c), "$1")
			}
			rows = append(rows, cells)
		}
		cells, filled = nil, false
	}
	for i := 0; i < len(text); i++ {
		c := text[i]
		filled = filled || c != '\n' && c != ' '
		switch {
		case c == '"' && quoted && i+1 < len(text) && text[i+1] == '"':
			cell.WriteByte('"')
			i++
		case c == '"':
			quoted = !quoted
		case c == ',' && !quoted:
			cells = append(cells, cell.String())
			cell.Reset()
		case c == '\n' && !quoted:
			endRow()
		default:
			cell.WriteByte(c)
		}
	}
	endRow()
	var out []map[string]string
	for _, row := range rows[1:] {
		v := map[string]string{}
		for i, name := range rows[0] {
			if v[name] = ""; i < len(row) {
				v[name] = row[i]
			}
		}
		out = append(out, v)
	}
	return out
}

type trip struct {
	t *testing.T
	s *store.Store
	a *testapi.API
}

func newTrip(t *testing.T, s *store.Store) trip {
	return trip{t, s, testapi.New(t, s, func(rt *httpapi.Router, d *core.Deps) {
		d.Audit = audit.New(audit.Options{Store: s, Env: d.Env, Now: d.Now, Log: d.Log})
		export.RegisterAccounts(rt, d)
		export.RegisterCategories(rt, d)
		export.RegisterTransactions(rt, d)
	})}
}

// move 把 from 的資料依網頁的方式匯出 CSV，再匯入 to。kinds 依序處理。
func (v trip) move(from, to string, kinds ...string) (results []response) {
	v.t.Helper()
	for _, kind := range kinds {
		w := v.a.Do(from, "GET", "/api/"+kind+"/export", "")
		if w.Code != 200 {
			v.t.Fatal(w.Code, w.Body)
		}
		body, err := json.Marshal(map[string]any{"rows": webRows(w.Body.String()), "autoCreate": true})
		if err != nil {
			v.t.Fatal(err)
		}
		got := send(v.t, newDeps(v.s), kind, to, string(body))
		if got.Status != 200 {
			v.t.Fatalf("%s 匯入失敗：%+v", kind, got)
		}
		results = append(results, got)
	}
	return results
}

func fill(t *testing.T, v trip, sql ...string) {
	t.Helper()
	testdb.User(t, v.s, "from")
	testdb.User(t, v.s, "to")
	for _, q := range sql {
		testdb.Exec(t, v.s, q)
	}
}

// same 比對兩個使用者用同一個查詢讀到的內容。
func (v trip) same(what, query string) {
	v.t.Helper()
	from, to := testdb.One[string](v.t, v.s, query, "from"), testdb.One[string](v.t, v.s, query, "to")
	if from != to {
		v.t.Errorf("%s\n原本　 %s\n匯入後 %s", what, from, to)
	}
}
