package dashboard

import (
	"cmp"
	"context"
	"slices"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/usersettings"
)

// homeStart 是首頁最上面的引導卡，一次最多一張，由這裡決定，網頁和 App 才會相同。
type homeStart struct {
	// Card 是 start（個人帳本還沒記過）、list（新帳號的起步清單）、done（清單都做完了）或 back（很久沒記帳）。
	Card string `json:"card"`
	// Name 是收起來時送給 PUT /api/user/settings/start 的名稱。start 不能收起來，沒有名稱。
	Name string `json:"name,omitzero"`
	// LastDate 是 back 的最後一筆在哪一天。
	LastDate string `json:"lastDate,omitzero"`
	// Steps 是 list 與 done 的三件事做了沒有。第一件是記第一筆，出現清單時一定做了。
	Steps *startSteps `json:"steps,omitzero"`
}

type startSteps struct {
	Budget    bool `json:"budget"`    // 這個月有總預算
	Balance   bool `json:"balance"`   // 有帳戶填過餘額，或加過別的帳戶
	Recurring bool `json:"recurring"` // 有固定收支
}

const (
	newcomerDays = 30 // 帳號建立不到這麼久才有起步清單。用了很久的人更新後不會突然看到
	awayDays     = 30 // 最後一筆在這麼久以前算很久沒記
)

// start 決定要放哪一張。過去的月份不放，只能看的人不教他記帳。
func (p *homePayload) start(ctx context.Context, tx pgx.Tx, id auth.Identity) (*homeStart, error) {
	personal := id.OwnerID == id.ActorID
	if !p.Current || id.Ledger != nil && id.Ledger.Role == auth.RoleViewer {
		return nil, nil
	}
	if !p.Started {
		if personal {
			return &homeStart{Card: "start"}, nil
		}
		return nil, nil
	}
	facts, err := dbq.New(tx).HomeStart(ctx, dbq.HomeStartParams{UserID: id.OwnerID, ActorID: id.ActorID, Today: p.Today})
	if err != nil {
		return nil, err
	}
	newcomer := facts.Joined > addDays(p.Today, -newcomerDays)
	away := usersettings.PutAway(facts.Layout)
	if newcomer {
		if !personal || slices.Contains(away, usersettings.StartList) {
			return nil, nil
		}
		balance := facts.Balance || slices.Contains(away, usersettings.StartBalance)
		out := &homeStart{Card: "list", Name: usersettings.StartList, Steps: &startSteps{p.Budget != nil, balance, facts.Recurring}}
		if *out.Steps == (startSteps{true, true, true}) {
			out.Card = "done"
		}
		return out, nil
	}
	// 剛搬來的人匯入的都是以前的帳，所以新帳號不說「好久不見」。
	if _, err := time.Parse(time.DateOnly, facts.LastDate); err != nil || facts.LastDate > addDays(p.Today, -awayDays) {
		return nil, nil //nolint:nilerr // 沒有交易，或很早以前匯入的日期看不懂
	}
	name := usersettings.StartBack(cmp.Or(id.SharedLedgerID(), "personal"), facts.LastDate)
	if slices.Contains(away, name) {
		return nil, nil
	}
	return &homeStart{Card: "back", Name: name, LastDate: facts.LastDate}, nil
}
