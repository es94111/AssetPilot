package webhooks

import (
	"errors"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/apitoken"
	"github.com/es94111/AssetPilot/server/internal/golden"
	"github.com/es94111/AssetPilot/server/internal/keyring"
)

// rejection 是 Node 拋出的 ApiTokenError。
type rejection struct {
	Error  string `json:"error"`
	Code   string `json:"code"`
	Status int    `json:"status"`
}

func rejected(err error) rejection {
	var e *apitoken.Error
	if errors.As(err, &e) {
		return rejection{e.Message, e.Code, e.Status}
	}
	return rejection{}
}

func TestIsBlockedIPAddress(t *testing.T) {
	for _, c := range golden.Load[struct {
		IP      string
		Blocked bool
	}](t, "webhook-ip") {
		if got := IsBlockedIPAddress(c.IP); got != c.Blocked {
			t.Errorf("IsBlockedIPAddress(%q) = %v，應為 %v", c.IP, got, c.Blocked)
		}
	}
}

func TestValidateURL(t *testing.T) {
	for _, c := range golden.Load[struct {
		Raw    any    `json:"raw"`
		Out    string `json:"out"`
		Name   string `json:"hostname"`
		Host   string `json:"host"`
		Port   string `json:"port"`
		Target string `json:"target"`
		rejection
	}](t, "webhook-url") {
		got, err := ValidateURL(c.Raw)
		if got != c.Out || rejected(err) != c.rejection {
			t.Errorf("ValidateURL(%q)\n得到 %q %+v\n應為 %q %+v", c.Raw, got, rejected(err), c.Out, c.rejection)
			continue
		}
		if err != nil {
			continue
		}
		e, _ := validate(c.Raw)
		if e.hostname != c.Name || e.host != c.Host || e.port != c.Port || e.path != c.Target {
			t.Errorf("%q 解析成 %+v，應為 %q %q %q %q", c.Raw, e, c.Name, c.Host, c.Port, c.Target)
		}
	}
}

func TestParseEvents(t *testing.T) {
	for _, c := range golden.Load[struct {
		Raw any      `json:"raw"`
		Out []string `json:"out"`
		rejection
	}](t, "webhook-events") {
		got, err := parseEvents(c.Raw)
		if len(got) != len(c.Out) || rejected(err) != c.rejection {
			t.Errorf("parseEvents(%#v) = %q %+v，應為 %q %+v", c.Raw, got, rejected(err), c.Out, c.rejection)
			continue
		}
		for i := range got {
			if got[i] != c.Out[i] {
				t.Errorf("parseEvents(%#v) = %q，應為 %q", c.Raw, got, c.Out)
			}
		}
	}
}

// 事件內容要和 JSON.stringify 一字不差，簽章才會和 Node 相同。
func TestPayloadAndSignature(t *testing.T) {
	for _, c := range golden.Load[struct {
		ID         string  `json:"id"`
		Type       string  `json:"type"`
		Amount     float64 `json:"amount"`
		Currency   *string `json:"currency"`
		Date       string  `json:"date"`
		AccountID  *string `json:"account_id"`
		CategoryID *string `json:"category_id"`
		Note       string  `json:"note"`
		Event      Event   `json:"event"`
		EventID    string  `json:"eventId"`
		Now        int64   `json:"now"`
		Secret     string  `json:"secret"`
		Seconds    int64   `json:"seconds"`
		Payload    string  `json:"payload"`
		Signature  string  `json:"signature"`
	}](t, "webhook-payload") {
		got, err := newEnvelope(c.EventID, c.Event, TransactionEventRow{
			ID: c.ID, Type: c.Type, Amount: c.Amount, Currency: c.Currency, Date: c.Date,
			AccountID: c.AccountID, CategoryID: c.CategoryID, Note: c.Note,
		}, c.Now).encode()
		if err != nil || got != c.Payload {
			t.Fatalf("得到 %s %v\n應為 %s", got, err, c.Payload)
		}
		if got := sign(c.Secret, got, c.Seconds); got != c.Signature {
			t.Fatalf("簽章 %s，應為 %s", got, c.Signature)
		}
	}
}

func TestRetryPolicy(t *testing.T) {
	for _, c := range golden.Load[struct {
		Attempt, Now int64
		Status       int
		Retry        bool
		At           *int64
	}](t, "webhook-retry") {
		at, ok := nextRetry(c.Attempt, c.Now)
		if ok != (c.At != nil) || ok && at != *c.At || retryable(c.Status) != c.Retry {
			t.Errorf("第 %d 次 HTTP %d 得到 %d %v %v，應為 %v %v", c.Attempt, c.Status, at, ok, retryable(c.Status), c.At, c.Retry)
		}
	}
}

func TestMasterKeyFormat(t *testing.T) {
	for _, c := range golden.Load[struct {
		Key     string `json:"key"`
		OK      bool   `json:"ok"`
		Payload string `json:"$payload"`
		rejection
	}](t, "webhook-master") {
		got, err := encryptWithMaster("whsec_測試", c.Key)
		if (err == nil) != c.OK || rejected(err) != c.rejection {
			t.Errorf("主密鑰 %q 得到 %v，應為 %v %+v", c.Key, err, c.OK, c.rejection)
			continue
		}
		if !c.OK {
			continue
		}
		for _, payload := range []string{got, c.Payload} {
			if plain, err := keyring.DecryptSecret(payload, c.Key); err != nil || plain != "whsec_測試" {
				t.Errorf("解開 %q 得到 %q %v", payload, plain, err)
			}
		}
	}
}
