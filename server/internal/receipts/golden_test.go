package receipts

import (
	"encoding/base64"
	"encoding/json"
	"encoding/json/jsontext"
	"reflect"
	"testing"
	"time"

	"github.com/es94111/AssetPilot/server/internal/golden"
	"github.com/es94111/AssetPilot/server/internal/jsin"
)

func TestParse(t *testing.T) {
	now := time.Date(2026, 10, 7, 2, 0, 0, 0, time.UTC)
	type result struct {
		Draft     Draft
		Warnings  []string
		HasFields bool
	}
	filledIn := map[string]int{}
	for i, c := range golden.Load[struct {
		Raw      jsontext.Value
		Timezone string
		Out      result
	}](t, "receipt-parse") {
		var in struct {
			Text   any            `json:"text"`
			Fields map[string]any `json:"fields"`
		}
		if string(c.Raw) == "null" {
			continue // Go 的供應商一定會回傳結果
		}
		if err := json.Unmarshal(c.Raw, &in); err != nil {
			t.Fatal(err)
		}
		text := ""
		if jsin.Truthy(in.Text) {
			text = jsin.Text(in.Text)
		}
		draft, warnings, err := parse(raw{text, in.Fields}, now, c.Timezone)
		if err != nil || !reflect.DeepEqual(draft, c.Out.Draft) || !reflect.DeepEqual(warnings, c.Out.Warnings) {
			got, _ := json.Marshal(draft)
			want, _ := json.Marshal(c.Out.Draft)
			t.Fatalf("第 %d 筆 %s\n得到 %s %v %v\n應為 %s %v", i, c.Raw, got, warnings, err, want, c.Out.Warnings)
		}
		for name, ok := range map[string]bool{"amount": draft.Amount != nil, "currency": draft.Currency != nil, "date": draft.Date != nil, "merchant": draft.Merchant != nil} {
			if ok {
				filledIn[name]++
			}
		}
	}
	t.Log(filledIn)
	for _, name := range []string{"amount", "currency", "date", "merchant"} {
		if filledIn[name] < 500 {
			t.Errorf("案例太偏，%s 只有 %d 筆有值", name, filledIn[name])
		}
	}
}

func TestUpload(t *testing.T) {
	for i, c := range golden.Load[struct {
		Data, Type    any
		Longest, Most int
		Out           struct {
			MimeType, Image, Error string
			Status                 int
		}
	}](t, "receipt-upload") {
		image, mime, err := decodeUpload(c.Data, c.Type, c.Longest, c.Most)
		status, message := 0, ""
		if err != nil {
			status, message = err.status, err.message
		}
		if base64.StdEncoding.EncodeToString(image) != c.Out.Image || mime != c.Out.MimeType || status != c.Out.Status || message != c.Out.Error {
			t.Fatalf("第 %d 筆 %v %v %d %d\n得到 %x %q %d %s\n應為 %+v", i, c.Data, c.Type, c.Longest, c.Most, image, mime, status, message, c.Out)
		}
	}
}
