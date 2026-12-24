package notices

import (
	"encoding/json"
	"encoding/json/jsontext"
	"testing"
	"time"

	"github.com/es94111/AssetPilot/server/internal/golden"
)

var fixtureNow = time.Date(2026, 11, 26, 4, 20, 0, 0, time.UTC)

func decode(t *testing.T, raw jsontext.Value) any {
	t.Helper()
	var v any
	if err := json.Unmarshal(raw, &v); err != nil {
		t.Fatal(err)
	}
	return v
}

// encoded 把結果轉成 JSON 再比，欄位名稱和 null 也會一起核對。
func encoded(t *testing.T, v any) string {
	t.Helper()
	b, err := json.Marshal(v)
	if err != nil {
		t.Fatal(err)
	}
	var again any
	if err := json.Unmarshal(b, &again); err != nil {
		t.Fatal(err)
	}
	b, _ = json.Marshal(again) // 欄位依名稱排序
	return string(b)
}

func TestRedact(t *testing.T) {
	t.Parallel()
	for i, c := range golden.Load[struct{ Text, Out string }](t, "notice-redact") {
		if got := redact(c.Text); got != c.Out {
			t.Fatalf("第 %d 筆 %q\n得到 %q\n應為 %q", i, c.Text, got, c.Out)
		}
	}
}

func TestPrepare(t *testing.T) {
	t.Parallel()
	for i, c := range golden.Load[struct {
		Value  jsontext.Value
		Status string
		Notice *Notice
	}](t, "notice-prepare") {
		status, got := prepare(decode(t, c.Value), fixtureNow)
		if c.Notice == nil {
			c.Notice = &Notice{}
		}
		if status != c.Status || got != *c.Notice {
			t.Fatalf("第 %d 筆 %.900s\n得到 %s %+v\n應為 %s %+v", i, c.Value, status, got, c.Status, *c.Notice)
		}
	}
}

func TestParseCompletion(t *testing.T) {
	t.Parallel()
	outcomes := map[string]int{}
	for i, c := range golden.Load[struct {
		Notice   Notice
		Payload  jsontext.Value
		Timezone string
		Out      jsontext.Value
	}](t, "notice-completion") {
		got, err := parseCompletion(decode(t, c.Payload), c.Notice, c.Timezone)
		want, have := encoded(t, decode(t, c.Out)), "null"
		if err == nil {
			have = encoded(t, got)
		}
		if have != want {
			t.Fatalf("第 %d 筆 %q\n回覆 %.900s\n得到 %s %v\n應為 %s", i, c.Notice.text(), c.Payload, have, err, want)
		}
		outcomes[got.Outcome]++
	}
	t.Log(outcomes)
	for _, outcome := range []string{"draft", "needs_review", "ignored", ""} {
		if outcomes[outcome] < 200 {
			t.Errorf("案例太偏，%q 只有 %d 筆：%v", outcome, outcomes[outcome], outcomes)
		}
	}
}

func TestEndpoint(t *testing.T) {
	for i, c := range golden.Load[struct {
		Value      jsontext.Value
		Out, Error string
	}](t, "notice-endpoint") {
		got, ok := normalizeEndpoint(decode(t, c.Value))
		if got != c.Out || ok != (c.Error == "") {
			t.Fatalf("第 %d 筆 %s\n得到 %q\n應為 %q %s", i, c.Value, got, c.Out, c.Error)
		}
	}
}

func TestMessages(t *testing.T) {
	for i, c := range golden.Load[struct {
		Notice Notice
		Out    []message
	}](t, "notice-messages") {
		got, err := messages(c.Notice, "Asia/Taipei")
		if err != nil || len(got) != 2 || got[0] != c.Out[0] || got[1] != c.Out[1] {
			t.Fatalf("第 %d 筆 %v\n得到 %+v\n應為 %+v", i, err, got, c.Out)
		}
	}
}
