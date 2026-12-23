package httpapi

import (
	"errors"
	"strconv"
	"testing"
)

func TestCheckVersion(t *testing.T) {
	const missing = `400 {"error":"請帶 expected_updated_at","code":"MissingExpectedUpdatedAt"}`
	const changed = `409 {"error":"此筆已被其他裝置修改，請重新整理後再操作","code":"OptimisticLockConflict"`
	for _, c := range []struct {
		updatedAt int64
		expected  any
		want      string
	}{
		{5, 5.0, ""}, {5, "5", ""}, {5, " 5 ", ""}, {1, true, ""},
		{5, nil, missing}, {5, "", missing}, {5, "abc", missing}, {5, 0.0, missing}, {5, -5.0, missing}, {5, "Infinity", missing},
		{5, 4.0, changed + `,"serverUpdatedAt":5}`}, {0, 4.0, changed + `}`},
	} {
		if got := rejection(CheckVersion(c.updatedAt, c.expected)); got != c.want {
			t.Errorf("%d %v 得到 %s，應為 %s", c.updatedAt, c.expected, got, c.want)
		}
	}
	if got := rejection(VersionNotFound()); got != `404 {"error":"NotFound","code":"NotFound"}` {
		t.Error(got)
	}
}

func rejection(err error) string {
	var reject *RejectError
	if !errors.As(err, &reject) {
		return ""
	}
	return strconv.Itoa(reject.Response.Status) + " " + string(reject.Response.Body)
}
