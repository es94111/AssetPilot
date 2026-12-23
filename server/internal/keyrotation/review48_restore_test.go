package keyrotation

import (
	"strings"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/backup"
	"github.com/es94111/AssetPilot/server/internal/keyring"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// 48 號審查：重新加密到一半（舊密文已讀進記憶體，還沒寫回），管理員還原了一份備份。
// 備份分別是輪替開始之前、準備好但還沒啟用、已經做完一批的時候留下的。
// 還原之後，新金鑰可能根本不存在，所以不能把用它加密的內容寫進去。這個測試應該要通過。
func TestReview48RestoreInTheMiddleOfABatch(t *testing.T) {
	for _, p := range []keyring.Purpose{keyring.PurposeAPIToken, keyring.PurposePhoto} {
		for _, taken := range []string{"輪替之前", "還沒啟用", "剛啟用"} {
			t.Run(string(p)+" "+taken, func(t *testing.T) {
				t.Parallel()
				s := testdb.New(t)
				r := start(t, s, newVars())
				want := r.fill(30)
				ctx := t.Context()
				backups := backup.From(r.d)
				var sql strings.Builder
				save := func(when string) {
					if when == taken {
						_, err := backups.CreateSQL(ctx, &sql, backup.SQLOptions{})
						ok(t, err)
					}
				}
				save("輪替之前")
				id := must(r.Prepare(ctx, p))(t)
				save("還沒啟用")
				ok(t, r.Activate(ctx, id, true))
				save("剛啟用")
				from := r.job(id).FromKid
				r.once(from, func() { ok(t, backups.RestoreSQL(ctx, backup.SQLText(sql.String()), backup.RestoreOptions{})) })
				_, err := r.Run(ctx, id, nil, nil)
				t.Log("還原後這次輪替得到：", err)
				r.readable(want)
				start(t, s, newerVars(r)).readable(want) // 重新啟動之後也要讀得到
			})
		}
	}
}
