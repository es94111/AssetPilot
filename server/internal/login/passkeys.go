package login

import (
	"context"
	"encoding/json/jsontext"
	"encoding/json/v2"
	"net/http"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/jsin"
	"github.com/es94111/AssetPilot/server/internal/passkey"
	"github.com/es94111/AssetPilot/server/internal/textx"
)

const (
	msgNoRegistration = "缺少註冊資料"
	msgDuplicate      = "此 Passkey 已註冊過"
	msgNoPasskey      = "找不到此 Passkey"
)

type passkeyInfo struct {
	ID         string  `json:"id"`
	DeviceName *string `json:"deviceName"`
	CreatedAt  *string `json:"createdAt"`
}

func (s *Service) listPasskeys(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	rows, err := dbq.New(s.d.Store.Pool).LoginListPasskeys(r.Context(), id.ActorID)
	if err != nil {
		return nil, err
	}
	var body struct {
		Passkeys []passkeyInfo `json:"passkeys"`
	}
	for _, row := range rows {
		body.Passkeys = append(body.Passkeys, passkeyInfo{row.CredentialID, row.DeviceName, row.CreatedAt})
	}
	return httpapi.JSON(http.StatusOK, body)
}

func (s *Service) deletePasskey(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	result, err := s.RemoveAccountLoginMethod(r.Context(), id.ActorID, PasskeyMethod(r.PathValue("id")))
	switch {
	case err != nil:
		return nil, err
	case result == Missing:
		return reject(http.StatusNotFound, msgNoPasskey)
	case result == LastMethod:
		return reject(http.StatusBadRequest, LastLoginMethodError)
	}
	return httpapi.JSON(http.StatusOK, success{true})
}

func (s *Service) renamePasskey(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	name := jsin.Trim(jsin.String(jsin.Read(r.Body, maxBody)["deviceName"]))
	if name == "" {
		return reject(http.StatusBadRequest, "請輸入名稱")
	}
	n, err := dbq.New(s.d.Store.Pool).LoginRenamePasskey(r.Context(), dbq.LoginRenamePasskeyParams{
		DeviceName: &name, CredentialID: r.PathValue("id"), UserID: id.ActorID,
	})
	if err != nil {
		return nil, err
	}
	if n == 0 {
		return reject(http.StatusNotFound, msgNoPasskey)
	}
	return httpapi.JSON(http.StatusOK, success{true})
}

// accountChallenge 同時回答新增 Passkey 之前要不要先驗證，網頁才不會登記到一半才被擋下。
func (s *Service) accountChallenge(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	need, err := s.AddMethodReauth(r.Context(), id)
	if err != nil {
		return nil, err
	}
	key, value := s.challenges.add(forAccount, challenge{userID: id.ActorID, binding: id.SessionID, fresh: need == ReauthNone})
	return httpapi.JSON(http.StatusOK, challengeResponse{Key: key, Challenge: value, Reauth: need})
}

// registerPasskey 新增一把 Passkey。只送 authentication 時是用既有的 Passkey 重新驗證身分，
// 通過之後這次登入五分鐘內可以新增登入方式。
func (s *Service) registerPasskey(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	body := jsin.Read(r.Body, maxBody)
	if !jsin.Truthy(body["registration"]) && jsin.Truthy(body["authentication"]) {
		if err := s.RequireReauth(r, id, body); err != nil {
			return nil, err
		}
		return httpapi.JSON(http.StatusOK, struct {
			Success         bool `json:"success"`
			Reauthenticated bool `json:"reauthenticated"`
		}{true, true})
	}
	if !jsin.Truthy(body["registration"]) || !jsin.Truthy(body["challengeKey"]) {
		return reject(http.StatusBadRequest, msgNoRegistration)
	}
	issued, ok := s.challenges.take(forAccount, text(body["challengeKey"]))
	if !ok {
		return reject(http.StatusBadRequest, msgBadChallenge)
	}
	if !issued.matchesSession(id) {
		return reject(http.StatusBadRequest, "Challenge 不匹配")
	}
	if !issued.fresh {
		if err := s.RequireReauth(r, id, nil); err != nil {
			return nil, err
		}
	}
	origin := s.origin(r)
	if origin == "" {
		return reject(http.StatusInternalServerError, msgNoOrigin)
	}
	cred, err := verifyRegistration(body["registration"], issued.value, origin)
	if err != nil {
		return reject(http.StatusBadRequest, "Passkey 註冊驗證失敗："+err.Error())
	}
	var added bool
	err = s.d.Store.InTx(r.Context(), func(tx pgx.Tx) error {
		if err := auth.HoldLogin(r.Context(), tx, id); err != nil {
			return err
		}
		added, err = insertPasskey(r.Context(), tx, id.ActorID, cred, body["deviceName"], s.d.Now())
		return err
	})
	if err != nil {
		return nil, err
	}
	if !added {
		return reject(http.StatusBadRequest, msgDuplicate)
	}
	return httpapi.JSON(http.StatusOK, struct {
		Success bool   `json:"success"`
		ID      string `json:"id"`
	}{true, cred.ID})
}

func verifyRegistration(v any, challenge, origin string) (passkey.Credential, error) {
	reg, err := passkey.ParseRegistration(v)
	if err != nil {
		return passkey.Credential{}, err
	}
	return passkey.VerifyRegistration(reg, challenge, origin)
}

// insertPasskey 對應 INSERT_PASSKEY_SQL 與 passkeyInsertParams。已經註冊過時回傳 false。
func insertPasskey(ctx context.Context, db dbq.DBTX, userID string, cred passkey.Credential, deviceName any, now time.Time) (bool, error) {
	transports, err := json.Marshal(cred.Transports, jsontext.AllowInvalidUTF8(true))
	if err != nil {
		return false, err
	}
	name := textx.Slice(jsin.Trim(jsin.String(deviceName)), 60)
	if name == "" {
		name = "Passkey"
	}
	n, err := dbq.New(db).LoginInsertPasskey(ctx, dbq.LoginInsertPasskeyParams{
		CredentialID: cred.ID, UserID: userID, PublicKey: cred.PublicKey, Algorithm: cred.Algorithm,
		Transports: new(string(transports)), DeviceName: &name, CreatedAt: new(now.UTC().Format(time.DateOnly)),
	})
	return n > 0, err
}
