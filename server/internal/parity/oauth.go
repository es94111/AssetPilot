package parity

import (
	"encoding/base64"
	"html"
	"net/url"
	"regexp"
	"strings"
)

var callbackAnchor = regexp.MustCompile(`<a href="([^"]+)"`)

// Keep the HTML for the normal response comparison. Extract only the code
// from the known synthetic callback, without following the redirect.
func callbackCode(body []byte, form map[string]string) (string, bool) {
	links := callbackAnchor.FindAllSubmatch(body, 2)
	if len(links) != 1 {
		return "", false
	}
	u, err := url.Parse(html.UnescapeString(string(links[0][1])))
	if err != nil || u.Fragment != "" {
		return "", false
	}
	values, err := url.ParseQuery(u.RawQuery)
	u.RawQuery = ""
	if err != nil || u.String() != form["redirect_uri"] || form["state"] == "" || len(values) != 3 ||
		len(values["state"]) != 1 || values.Get("state") != form["state"] ||
		len(values["iss"]) != 1 || values.Get("iss") != "https://example.test" || len(values["code"]) != 1 {
		return "", false
	}
	code := values.Get("code")
	return code, validOpaque(code, "ap_mcp_oauth_code_")
}

func validOpaque(value, prefix string) bool {
	raw, ok := strings.CutPrefix(value, prefix)
	if !ok || len(raw) != 43 {
		return false
	}
	buf, err := base64.RawURLEncoding.Strict().DecodeString(raw)
	return err == nil && len(buf) == 32
}
