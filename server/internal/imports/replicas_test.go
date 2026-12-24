package imports

import (
	"testing"

	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// 同一個人的兩次相同匯入同時送到兩個副本。同一個副本會以 409 拒絕第二份。
// 這裡寫的是使用者期望的結果，v6.18.0 的匯入鎖也只存在記憶體。
func TestReplicasImportTogether(t *testing.T) {
	t.Parallel()
	s := testdb.NewSize(t, 6)
	testdb.User(t, s, "u1")
	replicas := [2]*core.Deps{newDeps(s), newDeps(s)}
	testdb.Warm(t, s, 4)
	got := make([]response, 2)
	testdb.Together(2, func(i int) { got[i] = send(t, replicas[i], "transactions", "u1", twoRows) })
	t.Log(got)
	if n := testdb.One[int](t, s, "SELECT count(*) FROM transactions"); n != 2 {
		t.Errorf("匯入 2 筆，資料庫有 %d 筆", n)
	}
}
