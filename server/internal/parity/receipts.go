package parity

import (
	"crypto/sha256"
	"encoding/hex"
	"encoding/json/v2"
	"net/http"
	"strings"
)

// Receipt links a database value to the synthetic response that issued it.
// Only fingerprints travel to the parent. Neither cookies nor keys leave the runner.
type Receipt struct {
	Kind   string `json:"kind"`
	Digest string `json:"digest"`
	Extra  string `json:"extra,omitempty"`
}

func fingerprint(s string) string {
	digest := sha256.Sum256([]byte(s))
	return hex.EncodeToString(digest[:])
}

func (s *Side) recordReceipts(c Case, res *http.Response, raw []byte, issued string) {
	for _, cookie := range res.Cookies() {
		if cookie.Name == "authToken" && cookie.Value != "" && cookie.MaxAge >= 0 {
			s.Receipts = append(s.Receipts, Receipt{Kind: "session", Digest: fingerprint(cookie.Value)})
		}
	}
	switch c.Issued {
	case "api", "webhook":
		// Validated by redactIssued before this call.
		s.Receipts = append(s.Receipts, Receipt{Kind: c.Issued, Digest: fingerprint(issued), Extra: fingerprint(issued[:14])})
	case "notice", "mcp", "oauth-client", "oauth-code", "oauth-access", "recovery-session":
		s.Receipts = append(s.Receipts, Receipt{Kind: c.Issued, Digest: fingerprint(issued)})
	case "recovery-codes":
		var data struct {
			Codes []string `json:"codes"`
		}
		if json.Unmarshal(raw, &data) == nil {
			for _, code := range data.Codes {
				s.Receipts = append(s.Receipts, Receipt{Kind: "recovery-code", Digest: fingerprint("recovery-code:" + strings.ReplaceAll(code, "-", ""))})
			}
		}
	}
}
