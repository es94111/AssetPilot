package appauth

import (
	"crypto/sha256"
	"crypto/subtle"

	"github.com/es94111/AssetPilot/server/internal/auth"
)

// ticket 對應 AppAuthTicketEntry。裝置代碼的長度由使用者決定，只留雜湊，占用的記憶體才固定。
type ticket struct {
	userID       string
	sessionID    string
	tokenVersion int64
	device       [sha256.Size]byte
}

// issueTicket 對應 issueAppAuthTicket。deviceNonce 由呼叫端確認不是空字串。
func (s *Service) issueTicket(by auth.Identity, deviceNonce string) string {
	id := randomToken(32)
	s.tickets.Set(id, ticket{by.ActorID, by.SessionID, by.TokenVersion, sha256.Sum256([]byte(deviceNonce))})
	return id
}

// consumeTicket 對應 consumeAppAuthTicket，不能兌換時 ok 是 false。
//
// 裝置代碼沒帶或不符時票券一樣作廢，攔截到票券的人沒有第二次機會。
func (s *Service) consumeTicket(id, deviceNonce string) (t ticket, ok bool) {
	t, ok = s.tickets.Take(id)
	got := sha256.Sum256([]byte(deviceNonce))
	return t, ok && subtle.ConstantTimeCompare(t.device[:], got[:]) == 1
}
