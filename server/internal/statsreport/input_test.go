package statsreport

import (
	"encoding/json/v2"
	"errors"
	"reflect"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/golden"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/jsin"
)

func message(t *testing.T, err error) string {
	t.Helper()
	var reject *httpapi.RejectError
	if err == nil {
		return ""
	}
	var body struct {
		Error string `json:"error"`
	}
	if !errors.As(err, &reject) || reject.Response.Status != 400 || json.Unmarshal(reject.Response.Body, &body) != nil {
		t.Fatalf("應回 400：%v", err)
	}
	return body.Error
}

func TestDeliveryMatchesNode(t *testing.T) {
	for _, c := range golden.Load[struct {
		Body jsin.Body
		Out  string
	}](t, "report-delivery") {
		if got := message(t, checkDelivery(c.Body)); got != c.Out {
			t.Fatalf("%v 得到 %q，應為 %q", c.Body, got, c.Out)
		}
	}
}

func TestClampIntMatchesNode(t *testing.T) {
	for _, c := range golden.Load[struct {
		Value    any
		Min, Max int64
		Out      *int64
	}](t, "js-int") {
		want := int64(-99)
		if c.Out != nil {
			want = *c.Out
		}
		if got := clampInt(c.Value, c.Min, c.Max, -99); got != want {
			t.Errorf("%#v 限制在 %d～%d 得到 %d，應為 %d", c.Value, c.Min, c.Max, got, want)
		}
	}
}

func TestLegacyUpdateMatchesNode(t *testing.T) {
	for i, c := range golden.Load[struct {
		Body    any
		Current legacySchedule
		Out     struct {
			Error           string
			Next            legacySchedule
			UserIDsProvided bool
		}
	}](t, "legacy-schedule") {
		got, listed, err := parseLegacy(c.Body, c.Current)
		if text := message(t, err); text != c.Out.Error {
			t.Fatalf("第 %d 筆 %v 的錯誤是 %q，應為 %q", i, c.Body, text, c.Out.Error)
		}
		if err == nil && (listed != c.Out.UserIDsProvided || !reflect.DeepEqual(got, c.Out.Next)) {
			t.Fatalf("第 %d 筆 %v 得到 %+v %v，應為 %+v", i, c.Body, got, listed, c.Out)
		}
	}
}
