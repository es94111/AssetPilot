package login

import (
	"crypto/rand"
	"encoding/base64"
	"time"

	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/ids"
)

// purpose 是挑戰碼的用途，領取和使用的用途不同就無效。
type purpose int

const (
	forLogin    purpose = iota
	forAccount          // 新增 Passkey 或重新驗證身分，binding 是登入工作階段的 ID
	forRecovery         // binding 是復原工作階段的 ID
	forSetup            // binding 是首次設定憑證的雜湊
	purposes
)

const (
	challengeTTL  = 5 * time.Minute
	maxChallenges = 10_000 // 每種用途各自計算，大量索取登入挑戰碼不會擠掉其他用途
)

type challenge struct {
	value, userID, binding string
	// fresh 表示發出時已經確認過是本人，用它登記 Passkey 不必再驗證，中途超過五分鐘也能完成。
	fresh bool
}

// 挑戰碼和發出當下的身分確認只適用於同一次登入。
func (c challenge) matchesSession(id auth.Identity) bool {
	return c.userID == id.ActorID && c.binding != "" && c.binding == id.SessionID
}

type challenges [purposes]*httpapi.TTLMap[string, challenge]

func newChallenges(now func() time.Time) (c challenges) {
	for i := range c {
		c[i] = httpapi.NewTTLMap[string, challenge](challengeTTL, maxChallenges, now)
	}
	return c
}

// issue 對應 issuePasskeyChallenge。
func (c *challenges) issue(p purpose, userID, binding string) (key, value string) {
	return c.add(p, challenge{userID: userID, binding: binding})
}

func (c *challenges) add(p purpose, entry challenge) (key, value string) {
	var b [18]byte
	rand.Read(b[:])
	key, value = ids.UUID(), base64.RawURLEncoding.EncodeToString(b[:])
	entry.value = value
	c[p].Set(key, entry)
	return key, value
}

// take 對應 consumePasskeyChallenge。拿到別的用途時一樣作廢，不能再拿回原本的流程使用。
func (c *challenges) take(p purpose, key string) (challenge, bool) {
	for i, m := range c {
		if v, ok := m.Take(key); ok {
			return v, purpose(i) == p
		}
	}
	return challenge{}, false
}
