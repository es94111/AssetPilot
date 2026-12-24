package apiv1

import (
	"encoding/json"
	"reflect"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/apitoken"
	"github.com/es94111/AssetPilot/server/internal/golden"
)

func TestTransactionMatchesNode(t *testing.T) {
	for _, c := range golden.Load[struct {
		Row struct {
			ID               string   `json:"id"`
			Type             string   `json:"type"`
			Amount           *float64 `json:"amount"`
			Currency         *string  `json:"currency"`
			OriginalAmount   *float64 `json:"original_amount"`
			TWDAmount        *float64 `json:"twd_amount"`
			Date             *string  `json:"date"`
			CategoryID       *string  `json:"category_id"`
			AccountID        *string  `json:"account_id"`
			Note             *string  `json:"note"`
			ExcludeFromStats *int64   `json:"exclude_from_stats"`
			CreatedAt        *int64   `json:"created_at"`
			UpdatedAt        *int64   `json:"updated_at"`
		} `json:"row"`
		Out    any    `json:"out"`
		Cursor string `json:"cursor"`
	}](t, "v1-transaction") {
		row := record(c.Row)
		resp, err := apitoken.JSON(200, row.serialize())
		if err != nil {
			t.Fatal(err)
		}
		var got any
		if err := json.Unmarshal(resp.Body, &got); err != nil || !reflect.DeepEqual(got, c.Out) {
			t.Errorf("%+v 得到 %s，應為 %v", c.Row, resp.Body, c.Out)
		}
		// 游標逐字相同，外部程式存著的舊游標才能繼續用。
		if got, err := row.cursor().encode(); err != nil || got != c.Cursor {
			t.Errorf("%+v 的游標是 %s，應為 %s（%v）", c.Row, got, c.Cursor, err)
		}
	}
}

func TestCursorMatchesNode(t *testing.T) {
	accepted := 0
	for _, c := range golden.Load[struct {
		Raw string  `json:"raw"`
		Out *cursor `json:"out"`
	}](t, "v1-cursor") {
		got, valid := decodeCursor(c.Raw)
		if valid != (c.Out != nil) || valid && got != *c.Out {
			t.Errorf("%q 得到 %+v %v，應為 %+v", c.Raw, got, valid, c.Out)
		}
		if valid {
			accepted++
		}
	}
	if accepted < 200 {
		t.Errorf("只有 %d 個有效的游標，案例不足", accepted)
	}
}
