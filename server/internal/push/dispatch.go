package push

import (
	"context"
	"errors"
	"fmt"
	"slices"
	"strings"
	"time"

	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/ids"
	"github.com/es94111/AssetPilot/server/internal/textx"
	"github.com/es94111/AssetPilot/server/internal/usertime"
)

// maxFailures 對應 MAX_PUSH_FAILURES，連續失敗這麼多次就停用訂閱。
const maxFailures = 5

// Event 是一則要推播的事件。Key 由事件本身決定，和 Node 的 eventKeyOf 相同，
// 不管哪一邊先偵測到，同一則都只會送一次。
type Event struct{ Category, Key string }

func billDueEvent(accountID, cycleEnd string) Event {
	return Event{billDue, "bill:" + accountID + ":" + cycleEnd}
}

func budgetEvent(budgetID, month string) Event {
	return Event{budgetExceeded, "budget:" + budgetID + ":" + month}
}

func dividendEvent(dividendID string) Event { return Event{dividend, "dividend:" + dividendID} }

const invitationKey, joinedKey = "invitation:", "joined:"

func invitationEvent(id string) Event { return Event{ledgerNews, invitationKey + id} }

func joinedEvent(invitationID string) Event { return Event{ledgerNews, joinedKey + invitationID} }

// 發送結果，對應 PushDispatchResult.status。
const (
	statusDisabled       = "skipped_disabled"
	statusDuplicate      = "skipped_duplicate"
	statusNoSubscription = "skipped_no_subscription"
	statusCompleted      = "completed"
	statusFailed         = "failed"
	statusPostponed      = "postponed" // 手機的推播服務暫時收不下，下次掃描再送
)

type result struct {
	status                     string
	delivered, expired, failed int
	postponed                  int              // failed 裡確定沒有送出、可以再送的手機
	unknown                    int              // failed 裡沒有收到回應、不知道有沒有送到的手機
	refused                    []dbq.PushDevice // failed 裡權杖被拒絕的手機，還沒累計次數
	reasons                    []string         // 最多三個
}

func (r result) reason() string {
	if len(r.reasons) == 0 {
		return ""
	}
	return r.reasons[0]
}

// dispatch 對應 dispatchPushEvent：依序檢查種類開關、訂閱、是否送過，再發送。
//
// 沒有訂閱時不留紀錄，之後訂閱仍收得到。送過就算失敗也不重試，只有一個例外：
// 確定沒有裝置收到，而且有手機的推播服務暫時收不下時取消紀錄，下次掃描再送。
func (s *Service) dispatch(ctx context.Context, keys vapid, userID string, event Event) (result, error) {
	q := dbq.New(s.d.Store.Pool)
	allowed, err := preferences(ctx, q, userID)
	if err != nil {
		return result{}, err
	}
	if !allowed.allows(event.Category) {
		return result{status: statusDisabled}, nil
	}
	var subscriptions []dbq.PushActiveRow
	if keys != (vapid{}) { // 沒有瀏覽器推播的金鑰時，只送到手機
		if subscriptions, err = q.PushActive(ctx, userID); err != nil {
			return result{}, err
		}
	}
	devices, err := s.devicesOf(ctx, userID)
	if err != nil {
		return result{}, err
	}
	if len(subscriptions)+len(devices) == 0 {
		return result{status: statusNoSubscription}, nil
	}
	payload, err := event.notification().encode()
	if err != nil {
		return result{}, err
	}
	if err := ctx.Err(); err != nil {
		return result{}, err
	}
	// 從登記開始就不隨關機取消，否則可能留下紀錄卻沒有送出，這一則就再也收不到。
	ctx = context.WithoutCancel(ctx)
	id := ids.New()
	claimed, err := s.claim(ctx, id, userID, event)
	if err != nil {
		return result{}, err
	}
	if !claimed {
		return result{status: statusDuplicate}, nil
	}
	out, err := s.deliver(ctx, keys, payload, subscriptions)
	// 瀏覽器的失敗會累計次數，每五分鐘重送會太快停用它。狀態沒有寫完時，也可能有瀏覽器已經收到。
	final := err != nil || out.failed > 0
	err = errors.Join(err, s.deliverNative(ctx, &out, devices, event.alert()))
	out.settle()
	again := !final && out.delivered == 0 && out.postponed > 0 && out.unknown == 0
	if !again { // 重送時不累計，一則最多算一次
		err = errors.Join(err, s.countRefused(ctx, out.refused))
	}
	ctx, cancel := context.WithTimeout(ctx, writeTimeout)
	defer cancel()
	if again {
		out.status = statusPostponed
		return out, joinFinish(err, s.unclaim(ctx, id, event))
	}
	if err == nil && out.status == statusNoSubscription { // 登記之後訂閱剛好換人或刪除，讓這則以後還能送
		return out, s.unclaim(ctx, id, event)
	}
	if event.Category == ledgerNews { // 沒有發送紀錄可以寫，原因只留在伺服器紀錄
		if out.delivered == 0 {
			s.d.Log.Warn("帳本通知沒有送達", "user_id", userID, "reasons", out.reasons)
		}
		return out, err
	}
	reasons := out.reasons
	if err != nil {
		reasons = append(slices.Clip(reasons), err.Error())
	}
	record := dbq.PushFinishParams{ID: id, SendStatus: statusFailed, ErrorMessage: textx.Storable(strings.Join(reasons, "；"), 500)}
	if out.delivered > 0 { // 有裝置收到就算送達，狀態寫不進資料庫也一樣
		record.SendStatus, record.Delivered = "success", 1
	}
	return out, joinFinish(err, q.PushFinish(ctx, record))
}

// claim 登記這一則由自己發送，回傳 false 代表已經有人送過。
//
// web_push_send_log 的限制只收 Node 就有的三種。改限制會讓上一版的啟動檢查不通過，退不回去，所以帳本的通知不記在那裡：
// 邀請記在自己的 notified_at；有人加入只發生在加入的那一次請求，不會重複，不必登記。
func (s *Service) claim(ctx context.Context, id, userID string, event Event) (bool, error) {
	q := dbq.New(s.d.Store.Pool)
	invitation, invited := strings.CutPrefix(event.Key, invitationKey)
	n, err := int64(1), error(nil)
	switch {
	case event.Category != ledgerNews:
		n, err = q.PushClaim(ctx, dbq.PushClaimParams{
			ID: id, UserID: userID, Category: event.Category, EventKey: event.Key, SentAt: usertime.ISO(s.d.Now()),
		})
	case invited:
		n, err = q.PushClaimInvitation(ctx, dbq.PushClaimInvitationParams{ID: invitation, Now: s.d.NowMS()})
	}
	return n > 0, err
}

// unclaim 取消登記，下次掃描再送。
func (s *Service) unclaim(ctx context.Context, id string, event Event) error {
	q := dbq.New(s.d.Store.Pool)
	if event.Category != ledgerNews {
		return q.PushUnclaim(ctx, id)
	}
	if invitation, ok := strings.CutPrefix(event.Key, invitationKey); ok {
		return q.PushUnclaimInvitation(ctx, invitation)
	}
	return nil
}

func joinFinish(err, finish error) error {
	if err == nil {
		return finish
	}
	if finish != nil {
		return fmt.Errorf("%w（發送紀錄也無法更新：%w）", err, finish)
	}
	return err
}

// writeTimeout 是送出之後寫回資料庫的期限。
const writeTimeout = 5 * time.Second

// deliver 對應 deliverToSubscriptions，逐一送到每個訂閱並更新狀態。
//
// 開始後不隨請求或關機取消，否則會把中斷誤記成推播失敗。每個訂閱最多花 sendTimeout。
func (s *Service) deliver(ctx context.Context, keys vapid, payload []byte, subscriptions []dbq.PushActiveRow) (result, error) {
	ctx = context.WithoutCancel(ctx)
	out, now := result{}, s.d.NowMS()
	for _, row := range subscriptions {
		sent := s.send(ctx, keys, subscription{row.Endpoint, row.P256dh, row.Auth}, payload)
		if err := s.record(ctx, &out, row, sent, now); err != nil {
			return out, err
		}
	}
	out.settle()
	return out, nil
}

// settle 依送出的結果決定狀態。有一台收到就算完成。
func (r *result) settle() {
	switch {
	case r.delivered > 0:
		r.status = statusCompleted
	case r.failed > 0 || r.expired > 0:
		r.status = statusFailed
	default:
		r.status = statusNoSubscription
	}
}

// record 依推播服務的回覆更新訂閱：成功就歸零失敗次數，404 與 410 刪除，其他錯誤累計次數。
// 送出期間訂閱已經換人時不更新，也不計入結果。
func (s *Service) record(ctx context.Context, out *result, row dbq.PushActiveRow, sent error, now int64) error {
	ctx, cancel := context.WithTimeout(ctx, writeTimeout)
	defer cancel()
	q := dbq.New(s.d.Store.Pool)
	switch {
	case sent == nil:
		n, err := q.PushMarkDelivered(ctx, dbq.PushMarkDeliveredParams{
			Now: now, ID: row.ID, UserID: row.UserID, Endpoint: row.Endpoint, P256dh: row.P256dh, Auth: row.Auth,
		})
		out.delivered += int(n)
		return err
	case expired(sent):
		n, err := q.PushRemoveExpired(ctx, dbq.PushRemoveExpiredParams(row))
		out.expired += int(n)
		return err
	}
	n, err := q.PushMarkFailed(ctx, dbq.PushMarkFailedParams{
		MaxFailures: maxFailures, Now: now, ID: row.ID, UserID: row.UserID, Endpoint: row.Endpoint, P256dh: row.P256dh, Auth: row.Auth,
	})
	if err != nil || n == 0 {
		return err
	}
	out.failed++
	if len(out.reasons) < 3 {
		out.reasons = append(out.reasons, sent.Error())
	}
	return nil
}

// test 對應 sendTestNotification。不檢查種類開關，也不留發送紀錄，每次都會送出。
func (s *Service) test(ctx context.Context, userID string) (result, error) {
	keys, ok := s.configured(ctx)
	if !ok {
		return result{status: statusFailed, reasons: []string{"Web Push 金鑰未設定"}}, nil
	}
	payload, err := notification{
		Title: "測試推播通知", Body: "如果你看到這則通知，代表此裝置的推播設定正確。",
		Tag: "test:" + ids.UUID(), URL: "/settings/notifications",
	}.encode()
	if err != nil {
		return result{}, err
	}
	subscriptions, err := dbq.New(s.d.Store.Pool).PushActive(ctx, userID)
	if err != nil {
		return result{}, err
	}
	return s.deliver(ctx, keys, payload, subscriptions)
}
