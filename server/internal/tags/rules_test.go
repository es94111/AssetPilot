package tags

import (
	"encoding/json/v2"
	"errors"
	"reflect"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/golden"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
)

func TestRulesMatchNode(t *testing.T) {
	for i, c := range golden.Load[struct {
		Text, Key, Name, Error, Source, Joined, Mode string
		Raw, IDs, Color                              any
		Cell, Unique, Names                          []string
		Parsed                                       Mode
		ColorOK                                      bool
	}](t, "tag-rules") {
		name, err := ValidateName(c.Raw)
		message := ""
		if err != nil {
			message = err.Error()
		}
		got := []any{NameKey(c.Text), name, message, ParseCell(c.Source), DedupeIDs(c.IDs), FormatCell(c.Names), ParseMode(c.Mode), ValidColor(c.Color)}
		want := []any{c.Key, c.Name, c.Error, c.Cell, c.Unique, c.Joined, c.Parsed, c.ColorOK}
		if !reflect.DeepEqual(got, want) {
			t.Fatalf("第 %d 筆 %q %q\n得到 %q\n應為 %q", i, c.Text, c.Source, got, want)
		}
	}
}

func TestStatsMatchNode(t *testing.T) {
	for i, c := range golden.Load[struct {
		Links    []StatLink
		Selected []string
		Mode     Mode
		Out      Stats
	}](t, "tag-stats") {
		if got := Aggregate(c.Links, c.Selected, c.Mode); !reflect.DeepEqual(got, c.Out) {
			t.Fatalf("第 %d 筆\n得到 %+v\n應為 %+v", i, got, c.Out)
		}
	}
}

func TestErrorCarriesResponse(t *testing.T) {
	var reject *httpapi.RejectError
	if !errors.As(error(duplicate()), &reject) || reject.Response.Status != 409 {
		t.Fatalf("直接回傳 TagError 應送出原本的狀態碼：%+v", reject)
	}
	var body map[string]string
	if err := json.Unmarshal(reject.Response.Body, &body); err != nil {
		t.Fatal(err)
	}
	if want := map[string]string{"error": "標籤名稱已存在", "code": "TagNameDuplicate"}; !reflect.DeepEqual(body, want) {
		t.Errorf("回應 %v，應為 %v", body, want)
	}
}
