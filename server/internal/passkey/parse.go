package passkey

// ParseAssertion 與 ParseRegistration 從 jsin.Read 讀到的內容取值。
// 型別不符的欄位視為空白，由後續的驗證拒絕。

func ParseAssertion(v any) (Assertion, error) {
	var a Assertion
	outer, _ := v.(map[string]any)
	a.ID = str(outer["id"])
	res, err := response(outer, "authenticatorData")
	if err != nil {
		return a, err
	}
	a.Response.AuthenticatorData = str(res["authenticatorData"])
	a.Response.ClientDataJSON = str(res["clientDataJSON"])
	a.Response.Signature = str(res["signature"])
	return a, nil
}

func ParseRegistration(v any) (Registration, error) {
	var reg Registration
	outer, _ := v.(map[string]any)
	reg.ID = str(outer["id"])
	res, err := response(outer, "clientDataJSON")
	if err != nil {
		return reg, err
	}
	reg.Response.AuthenticatorData = str(res["authenticatorData"])
	reg.Response.ClientDataJSON = str(res["clientDataJSON"])
	reg.Response.PublicKey = str(res["publicKey"])
	if n, ok := res["publicKeyAlgorithm"].(float64); ok && n >= -65536 && n <= 65536 && n == float64(int(n)) {
		reg.Response.PublicKeyAlgorithm = int(n)
	}
	list, _ := res["transports"].([]any)
	for _, item := range list {
		if s, ok := item.(string); ok {
			reg.Response.Transports = append(reg.Response.Transports, s)
		}
	}
	return reg, nil
}

func str(v any) string { s, _ := v.(string); return s }

// response 沒有提供時，錯誤文字與 JavaScript 讀取 undefined 或 null 的欄位相同。
func response(outer map[string]any, first string) (map[string]any, error) {
	v, ok := outer["response"]
	if v == nil {
		missing := "null"
		if !ok {
			missing = "undefined"
		}
		return nil, nodeError("Cannot read properties of %s (reading '%s')", missing, first)
	}
	res, _ := v.(map[string]any)
	return res, nil
}
