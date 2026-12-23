// Package golden 拿 Node 版產生的標準答案逐筆驗證 Go 版。
package golden

import (
	"bytes"
	"encoding/binary"
	"encoding/hex"
	"encoding/json/jsontext"
	"encoding/json/v2"
	"errors"
	"math"
	"net/http"
	"os"
	"os/exec"
	"strings"
	"testing"
	"time"

	"github.com/cockroachdb/apd/v3"

	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/config"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/jsin"
	"github.com/es94111/AssetPilot/server/internal/money"
	"github.com/es94111/AssetPilot/server/internal/passkey"
	"github.com/es94111/AssetPilot/server/internal/recurring"
	"github.com/es94111/AssetPilot/server/internal/stocks"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/textx"
)

func load[T any](t *testing.T, name string) []T {
	t.Helper()
	b, err := os.ReadFile("../../testdata/golden/" + name + ".json")
	if err != nil {
		t.Fatal(err)
	}
	var v []T
	if err := json.Unmarshal(b, &v, json.MatchCaseInsensitiveNames(true)); err != nil {
		t.Fatal(err)
	}
	if len(v) == 0 {
		t.Fatalf("%s 是空的，不能當成通過", name)
	}
	t.Logf("%s：%d 筆", name, len(v))
	return v
}

// 忽略物件欄位順序。陣列順序、null、缺少欄位及所有值都必須一致。
func checkJSON(t *testing.T, index int, scenario string, got any, want jsontext.Value) {
	t.Helper()
	b, err := json.Marshal(got)
	if err != nil {
		t.Fatal(err)
	}
	actual := jsontext.Value(b)
	if err := actual.Canonicalize(); err != nil {
		t.Fatal(err)
	}
	if err := want.Canonicalize(); err != nil {
		t.Fatal(err)
	}
	if !bytes.Equal(actual, want) {
		// 萬筆對帳檔只列出首個差異附近的內容，避免測試日誌印出整份檔案。
		pos := 0
		for pos < min(len(actual), len(want)) && actual[pos] == want[pos] {
			pos++
		}
		start := max(0, pos-60)
		t.Fatalf("第 %d 組 %s 得到 %q，應為 %q（第 %d 位元組開始不同）", index, scenario,
			actual[start:min(pos+80, len(actual))], want[start:min(pos+80, len(want))], pos+1)
	}
}

func dec(t *testing.T, s string) *apd.Decimal {
	t.Helper()
	d, _, err := apd.NewFromString(s)
	if err != nil {
		t.Fatal(err)
	}
	return d
}

// Node 接受數字或原始小數字串。費稅與儲蓄目標都將空字串視為 0。
func fixtureDecimal(t *testing.T, raw jsontext.Value) *apd.Decimal {
	t.Helper()
	s := string(raw)
	if raw.Kind() == '"' {
		if err := json.Unmarshal(raw, &s); err != nil {
			t.Fatal(err)
		}
		if s == "" {
			s = "0"
		}
	}
	return dec(t, s)
}

func TestDuration(t *testing.T) {
	for _, c := range load[struct {
		In string   `json:"in"`
		MS *float64 `json:"ms"`
	}](t, "duration") {
		d, err := config.ParseJSDuration(c.In)
		if (err != nil) != (c.MS == nil) {
			t.Errorf("%q：錯誤狀態不同 %v", c.In, err)
		} else if err == nil && float64(d.Milliseconds()) != *c.MS {
			t.Errorf("%q = %v，應為 %v ms", c.In, d, *c.MS)
		}
	}
}

func TestNumbers(t *testing.T) {
	for _, c := range load[struct{ Bits, JSON, Round, Round2 string }](t, "numbers") {
		b, _ := hex.DecodeString(c.Bits)
		f := math.Float64frombits(binary.BigEndian.Uint64(b))
		if got := string(store.JSNumber(f)); got != c.JSON {
			t.Errorf("JSNumber(%v) = %s，應為 %s", f, got, c.JSON)
		}
		if got := string(store.JSNumber(money.JSRound(f))); got != c.Round {
			t.Errorf("JSRound(%v) = %s，應為 %s", f, got, c.Round)
		}
		if got := string(store.JSNumber(money.Round2(f))); got != c.Round2 {
			t.Errorf("Round2(%v) = %s，應為 %s", f, got, c.Round2)
		}
	}
}

func TestToTWD(t *testing.T) {
	for i, c := range load[struct {
		Scenario    string
		A           jsontext.Value
		R           *string
		F           int64
		Out         *int64
		InvalidRate bool
	}](t, "twd") {
		// Node writes the exact decimal text passed to decimal.js, including cents.
		amount := dec(t, string(c.A))
		var rate *apd.Decimal
		if c.R != nil {
			var err error
			rate, _, err = apd.NewFromString(*c.R)
			if err != nil {
				if !c.InvalidRate || c.Out != nil {
					t.Fatalf("第 %d 組 %s 匯率解析失敗 %v", i, c.Scenario, err)
				}
				continue
			}
		}
		if c.InvalidRate || c.Out == nil {
			t.Fatalf("第 %d 組 %s 預期拒絕匯率或缺少換算結果", i, c.Scenario)
		}
		got, err := money.ToTWD(amount, rate, apd.New(c.F, 0))
		if err != nil || got.Cmp(apd.New(*c.Out, 0)) != 0 {
			t.Errorf("第 %d 組 %s %s × %v + %d = %v，應為 %d (%v)", i, c.Scenario, amount, rate, c.F, got, *c.Out, err)
		}
	}
}

func TestFIFO(t *testing.T) {
	type tx struct {
		Type                    string
		Shares, Price, Fee, Tax float64
	}
	type lot struct{ Shares, Price, Fee string }
	type sellEntry struct {
		TradeIndex                                                   int
		SellRevenue, TotalCost, RealizedPL, CostPerShare, ReturnRate string
	}
	for i, c := range load[struct {
		Scenario, TotalShares, TotalCost, RealizedPL string
		Txs                                          []tx
		Lots                                         []lot
		Sells                                        []sellEntry
	}](t, "fifo") {
		if c.Lots == nil || c.Sells == nil {
			t.Fatalf("第 %d 組缺少剩餘批次或賣出明細", i)
		}
		var in []stocks.Trade
		f := func(x float64) *apd.Decimal { return dec(t, string(store.JSNumber(x))) }
		for _, x := range c.Txs {
			in = append(in, stocks.Trade{Sell: x.Type == "sell", Shares: f(x.Shares), Price: f(x.Price), Fee: f(x.Fee), Tax: f(x.Tax)})
		}
		got, err := stocks.CalcFIFO(in)
		if err != nil {
			t.Fatal(err)
		}
		eq := func(name string, g *apd.Decimal, want string) {
			if g == nil || g.Cmp(dec(t, want)) != 0 {
				t.Errorf("第 %d 組 %s %s = %v，應為 %s", i, c.Scenario, name, g, want)
			}
		}
		eq("股數", got.TotalShares, c.TotalShares)
		eq("成本", got.TotalCost, c.TotalCost)
		eq("損益", got.RealizedPL, c.RealizedPL)
		if len(got.Lots) != len(c.Lots) || len(got.Sells) != len(c.Sells) {
			t.Fatalf("第 %d 組 %s 剩餘批次或賣出筆數不同", i, c.Scenario)
		}
		for j, l := range c.Lots {
			eq("批次股數", got.Lots[j].Shares, l.Shares)
			eq("批次單價", got.Lots[j].Price, l.Price)
			eq("未分攤手續費", got.Lots[j].Fee, l.Fee)
		}
		for j, s := range c.Sells {
			sale := got.Sells[j]
			if sale.TradeIndex != s.TradeIndex {
				t.Errorf("第 %d 組賣出 %d 的交易位置 = %d，應為 %d", i, j, sale.TradeIndex, s.TradeIndex)
			}
			eq("賣出淨收入", sale.SellRevenue, s.SellRevenue)
			eq("賣出成本", sale.TotalCost, s.TotalCost)
			eq("已實現損益", sale.RealizedPL, s.RealizedPL)
			eq("每股成本", sale.CostPerShare, s.CostPerShare)
			eq("報酬率", sale.ReturnRate, s.ReturnRate)
		}
	}
}

func TestRecurringDates(t *testing.T) {
	for _, c := range load[struct {
		D, F string
		Out  *string
	}](t, "recurring-dates") {
		want := ""
		if c.Out != nil {
			want = *c.Out
		}
		if got := recurring.NextDate(c.D, c.F); got != want {
			t.Errorf("NextDate(%s, %s) = %q，應為 %q", c.D, c.F, got, want)
		}
	}
}

func TestClientIP(t *testing.T) {
	for _, c := range load[struct {
		XFF   string `json:"xff"`
		Trust bool   `json:"trust"`
		Out   string `json:"out"`
	}](t, "client-ip") {
		r := &http.Request{Header: http.Header{"X-Forwarded-For": {c.XFF}}, RemoteAddr: "10.0.0.1:1"}
		if got := httpapi.ClientIP(r, c.Trust); got != c.Out {
			t.Errorf("%q trust=%v → %q，應為 %q", c.XFF, c.Trust, got, c.Out)
		}
	}
}

func TestText(t *testing.T) {
	for _, c := range load[struct {
		In   string `json:"in"`
		Len  int    `json:"len"`
		NFKC string `json:"nfkc"`
	}](t, "text") {
		if textx.Len(c.In) != c.Len || textx.NFKC(c.In) != c.NFKC {
			t.Errorf("%q：長度 %d／%q，應為 %d／%q", c.In, textx.Len(c.In), textx.NFKC(c.In), c.Len, c.NFKC)
		}
	}
}

type testKeys struct{}

func (testKeys) Active() (string, []byte, bool) { return "", nil, false }
func (testKeys) Legacy() ([]byte, error)        { return []byte("golden-only-secret-not-real"), nil }
func (testKeys) ByID(kid string) ([]byte, error) {
	if kid != "k_test" {
		return nil, errors.New("沒有這把金鑰")
	}
	k := make([]byte, 32)
	for i := range k {
		k[i] = 7
	}
	return k, nil
}

func TestJWT(t *testing.T) {
	for _, c := range load[struct {
		Name  string `json:"name"`
		Token string `json:"token"`
		OK    bool   `json:"ok"`
		Now   int64  `json:"now"`
	}](t, "jwt") {
		cl, err := auth.Verify(testKeys{}, c.Token, time.Unix(c.Now, 0))
		if (err == nil) != c.OK {
			t.Errorf("%s：通過=%v，應為 %v (%v)", c.Name, err == nil, c.OK, err)
		}
		if err == nil && (cl.UserID != "u1" || cl.TokenVersion != 3 || cl.SessionID != "s1") {
			t.Errorf("%s：內容不同 %+v", c.Name, cl)
		}
	}
	tok, err := auth.Sign(testKeys{}, auth.Claims{UserID: "u1", TokenVersion: 3, SessionID: "s1"}, 7*24*time.Hour, time.Now())
	if err != nil {
		t.Fatal(err)
	}
	// 交給 testdata/verify-go-jwt.cjs，讓 Node 反向驗證
	cmd := exec.CommandContext(t.Context(), "node", "../../testdata/verify-go-jwt.cjs")
	cmd.Stdin = strings.NewReader(tok)
	if err := cmd.Run(); err != nil {
		t.Fatalf("Node 無法驗證 Go 的 JWT: %v", err)
	}
}

func TestPasskey(t *testing.T) {
	for _, c := range load[struct {
		Name      string            `json:"name"`
		Assertion passkey.Assertion `json:"assertion"`
		PublicKey string            `json:"publicKey"`
		Algorithm string            `json:"algorithm"`
		Stored    uint32            `json:"stored"`
		OK        bool              `json:"ok"`
		Counter   uint32            `json:"counter"`
	}](t, "passkey") {
		n, err := passkey.Verify(c.Assertion, passkey.Credential{ID: "cred-1", PublicKey: c.PublicKey, Algorithm: c.Algorithm, Counter: c.Stored}, "chal-1", "https://asset.example.com")
		if (err == nil) != c.OK || (err == nil && n != c.Counter) {
			t.Errorf("%s：通過=%v 計數=%d，應為 %v／%d (%v)", c.Name, err == nil, n, c.OK, c.Counter, err)
		}
	}
}

func TestCoerce(t *testing.T) {
	for _, c := range load[struct {
		In     any    `json:"in"`
		Number string `json:"number"`
		String string `json:"string"`
		Truthy bool   `json:"truthy"`
	}](t, "coerce") {
		n := jsin.Number(c.In)
		got := string(store.JSNumber(n))
		switch {
		case math.IsNaN(n):
			got = "NaN"
		case math.IsInf(n, 1):
			got = "Infinity"
		case math.IsInf(n, -1):
			got = "-Infinity"
		}
		if got != c.Number || jsin.String(c.In) != c.String || jsin.Truthy(c.In) != c.Truthy {
			t.Errorf("%#v → %s／%q／%v，應為 %s／%q／%v", c.In, got, jsin.String(c.In), jsin.Truthy(c.In), c.Number, c.String, c.Truthy)
		}
	}
	b := jsin.Read(strings.NewReader(`{"a":1,"a":"2","A":3,"s":"\ud800"}`), 1<<20)
	if b["a"] != "2" || b["A"] != 3.0 || b["s"] != "\ufffd" {
		t.Errorf("重複欄位或無效文字處理不同：%#v", b)
	}
	if b := jsin.Read(strings.NewReader(`{bad`), 1<<20); b == nil || len(b) != 0 {
		t.Errorf("格式錯誤應得到空物件：%#v", b)
	}
}
