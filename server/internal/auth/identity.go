package auth

// Role 是帳本成員的角色。
type Role string

const (
	RoleOwner  Role = "owner"
	RoleEditor Role = "editor"
	RoleViewer Role = "viewer"
)

// Identity 是通過登入檢查的身分。
//
// 共用帳本的資料屬於帳本，不屬於操作的人，所以兩個 ID 一定要分開：
//
//	OwnerID  資料擁有者。查詢、寫入和上鎖都用這個（Node 的 auth.userId）
//	ActorID  實際登入的人。稽核、個人設定和通知用這個（Node 的 auth.actorUserId）
type Identity struct {
	OwnerID string
	ActorID string
	// Timezone 在共用帳本是帳本的時區，其餘是使用者的時區。
	Timezone string

	Email        string
	DisplayName  string
	ThemeMode    string
	IsAdmin      bool
	AdminRole    string
	IsSuperAdmin bool

	SessionID    string
	TokenVersion int64

	// Ledger 只在帳本資料的 API 有值，其餘為 nil。
	Ledger *LedgerAccess
}

// SharedLedgerID 是這次選到的共用帳本，個人帳本時是空字串。
func (id Identity) SharedLedgerID() string {
	if id.Ledger == nil || !id.Ledger.Shared {
		return ""
	}
	return id.Ledger.ID
}

// LedgerAccess 是這次請求選到的帳本，以及操作者在帳本裡的角色。
type LedgerAccess struct {
	ID     string
	Role   Role
	Shared bool
}
