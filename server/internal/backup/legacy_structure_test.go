package backup

import (
	"fmt"
	"maps"
	"path/filepath"
	"slices"
	"strings"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// fillLegacy 在舊結構的每張表放兩列。整數欄位在舊結構是 double precision，用小數與大數各試一次。
func fillLegacy(t *testing.T, s *store.Store) {
	t.Helper()
	tables := columnsOf(t, s)
	pending := slices.Sorted(maps.Keys(tables))
	for len(pending) > 0 {
		var failed []string
		var last error
		for _, table := range pending {
			for i := range 2 {
				var names, values []string
				var args []any
				for _, c := range tables[table] {
					double := c.Type == "double precision"
					if double || c.Type == "integer" {
						c.Type = "bigint"
					}
					value, text := c.value(i, "9")
					if double && c.Check == "" && c.Parent == nil {
						value = []string{"0.1", "1766548800123"}[i]
					}
					if text {
						args = append(args, fmt.Sprintf("%s%s-%s-%d", awkward, table, c.Name, i))
						value = fmt.Sprintf("$%d", len(args))
					}
					names, values = append(names, ident(c.Name)), append(values, value)
				}
				_, err := s.Pool.Exec(t.Context(), "INSERT INTO "+ident(table)+" ("+strings.Join(names, ", ")+") VALUES ("+strings.Join(values, ", ")+")", args...)
				if err != nil && i == 0 && testdb.One[int](t, s, "SELECT count(*) FROM "+ident(table)) == 0 {
					failed, last = append(failed, table), fmt.Errorf("%s: %w", table, err)
					break
				}
			}
		}
		if len(failed) == len(pending) {
			t.Fatal("無法準備測試資料：", failed, last)
		}
		pending = failed
	}
}

// 正式站的舊結構，由 v6 或 v7 匯出，都要能在 v7 還原成一模一樣。
func TestLegacyStructureRoundTrip(t *testing.T) {
	t.Parallel()
	for _, from := range []string{"go", "node"} {
		for _, to := range []string{"舊結構", "全新的結構"} {
			t.Run(from+" 匯出，還原到"+to, func(t *testing.T) {
				t.Parallel()
				source, target := testdb.NewLegacy(t, 5), testdb.NewLegacy(t, 5)
				if to != "舊結構" {
					target = testdb.New(t)
				}
				fillLegacy(t, source)
				file := filepath.Join(t.TempDir(), "node.apb")
				if from == "node" {
					node(t, source, "export", file)
				} else {
					file = writeArchive(t, newService(t, source, nil))
				}
				want := contents(t, source)
				testdb.User(t, target, "只在目標庫，還原後要消失")
				if err := newService(t, target, nil).RestoreSQL(t.Context(), openFile(t, file), RestoreOptions{}); err != nil {
					t.Fatal(err)
				}
				diff(t, from, contents(t, target), forgotten(want))
				if structure(t, target) != structure(t, source) {
					t.Error("還原後的結構和原本不同")
				}
				if extra, err := target.VerifySchema(t.Context()); err != nil || len(extra) > 0 {
					t.Error("還原後過不了啟動檢查：", extra, err)
				}
			})
		}
	}
}

// v7 匯出的備份要能在退回 v6 之後還原。
func TestLegacyStructureBackToNode(t *testing.T) {
	t.Parallel()
	source, target := testdb.NewLegacy(t, 5), testdb.NewLegacy(t, 5)
	fillLegacy(t, source)
	node(t, source, "export", filepath.Join(t.TempDir(), "unused.apb")) // Node 啟動時會補預設資料
	want := contents(t, source)
	node(t, target, "import", writeArchive(t, newService(t, source, nil)))
	diff(t, "Go 匯出、Node 還原", contents(t, target), want)
}
