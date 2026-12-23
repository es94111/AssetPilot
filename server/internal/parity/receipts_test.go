package parity

import (
	"encoding/json/v2"
	"net/http"
	"strings"
	"testing"
)

func TestReceipts(t *testing.T) {
	s := &Side{}
	h := http.Header{}
	h.Add("Set-Cookie", "authToken=synthetic-session; HttpOnly")
	h.Add("Set-Cookie", "authToken=; Max-Age=0")
	h.Add("Set-Cookie", "other=synthetic-unrelated")
	s.recordReceipts(Case{Issued: "recovery-codes"}, &http.Response{Header: h}, []byte(`{"codes":["AAAA-BBBB","CCCC-DDDD"]}`), "AAAA-BBBB")
	s.recordReceipts(Case{Issued: "api"}, &http.Response{}, nil, "synthetic-issued-value")
	if len(s.Receipts) != 4 || s.Receipts[0].Digest != fingerprint("synthetic-session") ||
		s.Receipts[1].Digest != fingerprint("recovery-code:AAAABBBB") ||
		s.Receipts[2].Digest != fingerprint("recovery-code:CCCCDDDD") ||
		s.Receipts[3].Extra != fingerprint("synthetic-issu") {
		t.Fatal("missing session, recovery code or prefix fingerprint")
	}
	data, err := json.Marshal(s.Receipts)
	if err != nil || strings.Contains(string(data), "synthetic") || strings.Contains(string(data), "AAAA") {
		t.Fatal("receipt exposed a credential")
	}
}
