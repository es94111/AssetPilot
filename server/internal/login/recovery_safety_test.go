package login

import (
	"fmt"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// 不知道復原碼的人，只靠信箱不能擋住本人復原。
//
// 正確行為：復原碼是 160 位元的亂數，猜不到，限制來源 IP 就夠。以信箱計次等於讓任何人都能鎖住別人的復原。
func TestStrangerCannotBlockRecovery(t *testing.T) {
	t.Parallel()
	f := setup(t, nil, nil)
	testdb.User(t, f.db, "u1")
	code := f.codes(t, f.session(t, "u1"))[0]
	from := func(ip, code string) int {
		r := newRequest(t.Context(), "POST", verifyPath, "", fields{"email": "u1@example.test", "code": code})
		r.Header.Set("X-Forwarded-For", ip)
		return f.serve(r).Code
	}
	for i := range 5 {
		if got := from(fmt.Sprint("198.51.100.", i), fmt.Sprintf("0000-0000-0000-0000-0000-0000-0000-%04d", i)); got != 401 {
			t.Fatalf("第 %d 次亂猜得到 %d", i+1, got)
		}
	}
	if got := from("203.0.113.77", code); got != 200 {
		t.Errorf("本人從別的 IP 輸入正確的復原碼，得到 %d", got)
	}
}
