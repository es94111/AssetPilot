package auth_test

import (
	"os"
	"path/filepath"
	"regexp"
	"slices"
	"strings"
	"testing"
	"time"

	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/config"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// 只有 Gmail 的兩個網域整理點與加號，其他一律照原樣。
func TestMailbox(t *testing.T) {
	for email, want := range map[string]string{
		" John.Smith+Home@GMail.com ": "johnsmith@gmail.com", "j.o.h.n@googlemail.com": "john@gmail.com", "john@gmail.com": "john@gmail.com",
		"john.smith@example.test": "john.smith@example.test", "john+home@example.test": "john+home@example.test",
		"john.smith@gmail.com.tw": "john.smith@gmail.com.tw", "john.smith@mail.gmail.com": "john.smith@mail.gmail.com", "a.b@mygmail.com": "a.b@mygmail.com",
		"a.b@c@gmail.com": "a.b@c@gmail.com", "@gmail.com": "@gmail.com", "": "",
	} {
		if got := auth.Mailbox(email); got != want {
			t.Errorf("%q 得到 %q，應為 %q", email, got, want)
		}
	}
}

// 查詢裡比對信箱的 CASE 抄了很多份，每一份都要相同，而且和 Mailbox 一致。改漏一份，那個功能就認不出同一個人。
func TestMailboxInQueries(t *testing.T) {
	files, err := filepath.Glob("../../db/queries/*.sql")
	if err != nil {
		t.Fatal(err)
	}
	expression := regexp.MustCompile(`CASE WHEN (\S+) ~ '[^']*gmail[^']*' THEN .+? END`)
	seen, copies := map[string]bool{}, 0
	for _, file := range files {
		b, err := os.ReadFile(file)
		if err != nil {
			t.Fatal(err)
		}
		for _, m := range expression.FindAllStringSubmatch(string(b), -1) {
			same := strings.NewReplacer(" "+m[1]+" ", " $1::text ", "("+m[1]+",", "($1::text,").Replace(m[0])
			seen[same], copies = true, copies+1
			if column := strings.TrimPrefix(strings.TrimSuffix(m[1], ")"), "LOWER("); !regexp.MustCompile(`^(\w+\.)?email$`).MatchString(column) {
				t.Errorf("%s 比對的是 %s", file, m[1])
			}
			// 邀請存的都是小寫，帳號的信箱可能有大寫。
			if users := strings.HasSuffix(strings.TrimSuffix(m[1], ")"), "u.email") || file == "../../db/queries/auth.sql"; users && !strings.HasPrefix(m[1], "LOWER(") && !strings.Contains(m[1], "i.") {
				t.Errorf("%s 的 %s 沒有轉成小寫", file, m[1])
			}
		}
		if all := strings.Count(string(b), "googlemail"); all != len(expression.FindAllString(string(b), -1)) {
			t.Errorf("%s 有 %d 處 googlemail，只認得出 %d 處", file, all, len(expression.FindAllString(string(b), -1)))
		}
	}
	if len(seen) != 1 || copies < 10 {
		t.Fatalf("%d 份 CASE 有 %d 種寫法", copies, len(seen))
	}
	db := testdb.New(t)
	for sql := range seen {
		for _, email := range []string{
			"john.smith+home@gmail.com", "j.o.h.n@googlemail.com", "john@gmail.com", "john.smith@example.test", "john+home@example.test", "john.smith@gmail.com.tw",
			"john.smith@mail.gmail.com", "a.b@mygmail.com", "a.b@c@gmail.com", "@gmail.com", "+x@gmail.com", "...@gmail.com", "a+b+c@gmail.com", "王.小明@gmail.com", "",
		} {
			if got := testdb.One[string](t, db, "SELECT "+sql, email); got != auth.Mailbox(email) {
				t.Errorf("%q 在資料庫是 %q，程式是 %q", email, got, auth.Mailbox(email))
			}
		}
	}
}

// 不在名單上、但收到帳本邀請的人。沒有設定或寫錯時和以前完全相同。
func TestInvitedRegistration(t *testing.T) {
	db := testdb.New(t)
	testdb.Exec(t, db, "INSERT INTO system_bootstrap (id, token_hash, expires_at, completed_at) VALUES (1, 'h', 9999999999999, 1) ON CONFLICT (id) DO UPDATE SET completed_at = 1")
	for _, id := range []string{"boss", "reader", "member", "gone"} {
		testdb.User(t, db, id)
		testdb.Exec(t, db, "INSERT INTO financial_ledgers (id, name, owner_user_id, data_owner_id, is_shared) VALUES ('l-' || $1, 'x', $1, 'ledger-data:' || $1, 1)", id)
	}
	testdb.Exec(t, db, "UPDATE users SET is_admin = 0, admin_role = 'super'") // 欄位的預設值就是 super，不是管理員時不算數
	testdb.Exec(t, db, "UPDATE users SET is_admin = 1 WHERE id IN ('boss', 'gone')")
	testdb.Exec(t, db, "UPDATE users SET is_admin = 1, admin_role = 'readonly' WHERE id = 'reader'")
	testdb.Exec(t, db, "UPDATE users SET is_active = 0 WHERE id = 'gone'")
	invite := func(by, email, change string) {
		t.Helper()
		testdb.Exec(t, db, "INSERT INTO ledger_invitations (id, ledger_id, email, role, token_hash, invited_by, created_at, expires_at) VALUES ($2, 'l-' || $1, $2, 'viewer', $2, $1, 1, 9999999999999)", by, email)
		if change != "" {
			testdb.Exec(t, db, "UPDATE ledger_invitations SET "+change+" WHERE id = $1", email)
		}
	}
	invite("boss", "boss@x.test", "")
	invite("boss", "john.smith@gmail.com", "")
	invite("reader", "reader@x.test", "")
	invite("member", "member@x.test", "")
	invite("gone", "gone@x.test", "")
	invite("boss", "revoked@x.test", "revoked_at = 1")
	invite("boss", "used@x.test", "accepted_at = 1")
	invite("boss", "late@x.test", "expires_at = 1")
	const refused = "此 Email 未被管理員允許註冊"
	const closed = "目前已關閉第三方服務註冊，請聯絡管理員開放第三方登入"
	for _, rule := range []struct{ sql, reason string }{
		{"UPDATE system_settings SET public_registration = 1, allowed_registration_emails = 'vip@x.test'", refused},
		{"UPDATE system_settings SET public_registration = 0, allowed_registration_emails = ''", closed},
	} {
		testdb.Exec(t, db, rule.sql)
		for mode, allowed := range map[string]string{
			"none": "", "ADMIN": "", "yes": "", "": "boss@x.test johnsmith@gmail.com j.ohn.smith+home@googlemail.com", "admin": "boss@x.test johnsmith@gmail.com j.ohn.smith+home@googlemail.com",
			"member": "boss@x.test johnsmith@gmail.com j.ohn.smith+home@googlemail.com reader@x.test member@x.test",
		} {
			s := auth.New(auth.Options{Store: db, Env: config.FromMap(map[string]string{"INVITED_REGISTRATION": mode}), Now: func() time.Time { return time.UnixMilli(1_797_998_400_000) }})
			for _, email := range []string{"boss@x.test", "johnsmith@gmail.com", "j.ohn.smith+home@googlemail.com", "reader@x.test", "member@x.test", "gone@x.test", "revoked@x.test", "used@x.test", "late@x.test", "nobody@x.test"} {
				got, err := s.RegistrationDenied(t.Context(), db.Pool, email)
				want := rule.reason
				if slices.Contains(strings.Fields(allowed), email) {
					want = ""
				}
				if err != nil || got != want {
					t.Errorf("設定 %q，%s：得到 %q %v，應為 %q", mode, email, got, err, want)
				}
			}
		}
	}
	// 一份邀請只能開一個帳號。信箱是自己打的、沒有證明過的帳號不算，不然誰都能先占住別人的信箱。
	testdb.User(t, db, "first")
	s := auth.New(auth.Options{Store: db, Env: config.FromMap(nil), Now: func() time.Time { return time.UnixMilli(1_797_998_400_000) }})
	for verified, want := range map[int]string{0: "", 1: closed} {
		testdb.Exec(t, db, "UPDATE users SET email = 'John.Smith@gmail.com', email_verified_at = $1 WHERE id = 'first'", verified)
		if got, err := s.RegistrationDenied(t.Context(), db.Pool, "johnsmith+again@gmail.com"); err != nil || got != want {
			t.Errorf("已經有帳號，證明過=%d：得到 %q %v，應為 %q", verified, got, err, want)
		}
	}
}
