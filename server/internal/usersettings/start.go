package usersettings

import (
	"net/http"
	"regexp"
	"slices"

	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/jsin"
)

// startKey 是首頁引導卡在 dashboard_layout 裡的欄位，和 home 並存。
const startKey = "start"

// maxPutAway 只記得最近收起來的這幾張。
const maxPutAway = 50

// StartList 是起步清單的名稱。
const StartList = "list"

// StartBalance 代表清單裡的「現在有多少錢」填過了。填的金額剛好等於記過的收支時，存進去的期初餘額是 0，
// 和沒有填過一模一樣，所以要另外記。
const StartBalance = "balance"

// StartBack 是「好久不見」的名稱。帶著帳本和最後一筆的日期，之後又隔很久時會再出現一次。
func StartBack(ledgerID, date string) string { return "back:" + ledgerID + ":" + date }

var cardName = regexp.MustCompile(`^(list|balance|back:[\w:.-]{1,100}:\d{4}-\d{2}-\d{2})$`)

type startCards struct {
	PutAway []string `json:"putAway"`
}

// PutAway 列出收起來的引導卡。layout 是資料庫裡的 dashboard_layout。
func PutAway(layout string) []string {
	fields, _ := parseJSON(layout).(map[string]any)
	start, _ := fields[startKey].(map[string]any)
	list, _ := start["putAway"].([]any)
	out := []string{}
	for _, item := range list {
		if name, ok := item.(string); ok && !slices.Contains(out, name) {
			out = append(out, name)
		}
	}
	return out
}

// saveStart 對應 PUT /api/user/settings/start：收起首頁的一張引導卡或清單裡的一件事，或把它放回來。
// 跟著登入的人，換裝置也不會再出現。
func (h handlers) saveStart(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	body := jsin.Read(r.Body, maxBody)
	name, _ := body["name"].(string)
	away, ok := body["putAway"].(bool)
	switch {
	case !cardName.MatchString(name):
		return nil, invalid("name", "沒有這一張引導卡")
	case !ok:
		return nil, invalid("putAway", "putAway 要是 true 或 false")
	}
	var next startCards
	if err := h.changeLayout(r.Context(), id.ActorID, startKey, func(saved string) any {
		next.PutAway = slices.DeleteFunc(PutAway(saved), func(other string) bool { return other == name })
		if away {
			next.PutAway = append(next.PutAway, name)
		}
		next.PutAway = next.PutAway[max(0, len(next.PutAway)-maxPutAway):]
		return next
	}); err != nil {
		return nil, err
	}
	return private(httpapi.JSON(http.StatusOK, next))
}
