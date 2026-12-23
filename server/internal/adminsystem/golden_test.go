package adminsystem

import (
	"encoding/json/v2"
	"errors"
	"reflect"
	"strings"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/golden"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
)

// message 取出拒絕請求時的錯誤文字。
func message(t *testing.T, err error) string {
	t.Helper()
	if err == nil {
		return ""
	}
	var reject *httpapi.RejectError
	if !errors.As(err, &reject) {
		t.Fatal(err)
	}
	var body struct {
		Error string `json:"error"`
	}
	if reject.Response.Status != 400 || json.Unmarshal(reject.Response.Body, &body) != nil {
		t.Fatalf("應回 400：%d %s", reject.Response.Status, reject.Response.Body)
	}
	return body.Error
}

func TestCertMatchesNode(t *testing.T) {
	good, bad := 0, 0
	for i, c := range golden.Load[struct {
		PEM, Error string
		Out        *certInfo
	}](t, "origin-cert") {
		got, err := describe(c.PEM)
		if c.Out == nil {
			bad++
			if err == nil || err.Error() != c.Error {
				t.Errorf("第 %d 筆錯誤是 %v，應為 %s\n%.120q", i, err, c.Error, c.PEM)
			}
			continue
		}
		good++
		if err != nil || !reflect.DeepEqual(got, *c.Out) {
			a, _ := json.Marshal(got)
			b, _ := json.Marshal(c.Out)
			t.Errorf("第 %d 筆\nGo   %s %v\nNode %s", i, a, err, b)
		}
		if t.Failed() && i > 60 {
			break
		}
	}
	if good < 1000 || bad < 100 {
		t.Errorf("案例不足：正確 %d、錯誤 %d", good, bad)
	}
}

func TestSettingsMatchNode(t *testing.T) {
	for i, c := range golden.Load[struct {
		Body any
		Out  struct {
			Error          string
			ProvidedFields []string
			Updates        map[string]any
		}
	}](t, "settings-update") {
		u, err := parseSettings(c.Body)
		if got := message(t, err); got != c.Out.Error {
			t.Fatalf("第 %d 筆 %v 的錯誤是 %q，應為 %q", i, c.Body, got, c.Out.Error)
		}
		if err != nil {
			continue
		}
		got := map[string]any{}
		for name, v := range map[string]any{
			"publicRegistration": u.publicRegistration, "allowedRegistrationEmails": u.allowedRegistrationEmails, "adminIpAllowlist": u.adminIPAllowlist,
			"routeAuditMode": u.routeAuditMode, "transactionPhotoStorage": u.transactionPhotoStorage, "transactionPhotoMaxBytes": u.transactionPhotoMaxBytes,
			"stockAutoUpdateEnabled": u.stockAutoUpdateEnabled, "stockAutoUpdateIntervalMin": u.stockAutoUpdateIntervalMin,
		} {
			switch v := v.(type) {
			case *bool:
				if v != nil {
					got[name] = *v
				}
			case *string:
				if v != nil {
					got[name] = *v
				}
			case *int64:
				if v != nil {
					got[name] = float64(*v)
				}
			}
		}
		for name, v := range c.Out.Updates {
			if list, ok := v.([]any); ok {
				c.Out.Updates[name], _ = joinList(list)
			}
			if v == 1e21 { // 超過資料庫上限，Node 在寫入時失敗並回 500
				if !u.tooLarge {
					t.Fatalf("第 %d 筆應標記為超過上限", i)
				}
				delete(c.Out.Updates, name)
				delete(got, name)
			}
		}
		if !reflect.DeepEqual(got, c.Out.Updates) || !reflect.DeepEqual(u.provided, c.Out.ProvidedFields) {
			t.Fatalf("第 %d 筆 %v 得到 %v %v，應為 %v %v", i, c.Body, got, u.provided, c.Out.Updates, c.Out.ProvidedFields)
		}
	}
}

func TestDeleteTargetMatchesNode(t *testing.T) {
	for _, c := range golden.Load[struct {
		Target, Confirm *string
		Out             struct{ Target, Error string }
	}](t, "cert-delete") {
		text := func(s *string) string {
			if s == nil {
				return ""
			}
			return *s
		}
		got, err := deleteTarget(text(c.Target), text(c.Confirm))
		if got != c.Out.Target || message(t, err) != c.Out.Error {
			t.Fatalf("%v %v 得到 %q %v，應為 %+v", c.Target, c.Confirm, got, err, c.Out)
		}
	}
}

func TestPEMErrorsNeverQuoteInput(t *testing.T) {
	_, err := describe("-----BEGIN PRIVATE KEY-----\nsecret-material\n-----END PRIVATE KEY-----")
	if err == nil || strings.Contains(err.Error(), "secret") || !errors.Is(err, errBase64) {
		t.Errorf("%v", err)
	}
}
