package golden

import (
	"maps"
	"slices"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/passkey"
)

func TestPasskeyRegistration(t *testing.T) {
	cases := load[struct {
		ID, Mode, Challenge string
		Registration        passkey.Registration
		Out                 *struct {
			ID, Algorithm string
			Transports    []string
		}
	}](t, "passkey-register")
	modes := make(map[string]int)
	accepted := 0
	for i, c := range cases {
		modes[c.Mode]++
		if (c.Out != nil) != (c.Mode == "valid" || c.Mode == "synced") {
			t.Fatalf("第 %d 組 %s 的註冊預期與情境不同", i, c.Mode)
		}
		got, err := passkey.VerifyRegistration(c.Registration, c.Challenge, "https://asset.example.com")
		if c.Out == nil {
			if err == nil || got.ID != "" || got.PublicKey != "" {
				t.Fatalf("第 %d 組 %s 應拒絕且不回傳憑證", i, c.Mode)
			}
			continue
		}
		if err != nil {
			t.Fatalf("第 %d 組 %s 應通過：%v", i, c.Mode, err)
		}
		if got.ID != c.Out.ID || got.ID != c.ID || got.PublicKey != c.Registration.Response.PublicKey ||
			got.Algorithm != c.Out.Algorithm || !slices.Equal(got.Transports, c.Out.Transports) || got.Counter != 0 {
			t.Fatalf("第 %d 組 %s 的憑證或初始計數不同", i, c.Mode)
		}
		accepted++
	}
	expected := map[string]int{
		"valid": 224, "synced": 222, "no-uv": 222, "rp": 222, "origin": 222,
		"cross": 222, "type": 222, "challenge": 222, "algorithm": 222,
	}
	if !maps.Equal(modes, expected) || accepted != 446 {
		t.Fatalf("註冊案例分布 %v，通過 %d 筆，應有 446 筆", modes, accepted)
	}
}
