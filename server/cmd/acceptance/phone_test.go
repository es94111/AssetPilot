package main

import (
	"net/http"
	"strings"
	"testing"
)

func TestPhoneRecentFeeOrder(t *testing.T) {
	const purchase = `{"id":"buy","linked_id":"fee","type":"expense","is_fx_fee":0,"date":"2026-12-02","created_at":1796169600000,"amount":803}`
	const fee = `{"id":"fee","linked_id":"buy","type":"expense","is_fx_fee":1,"date":"2026-12-02","created_at":1796169600000,"amount":12}`
	later := strings.Replace(fee, "9600000", "9600001", 1)
	shape := func(label, field, a, b string) any {
		p := phone{label: label}
		return p.shape([]byte(`{"`+field+`":[`+a+","+b+`]}`), http.Header{"Content-Type": {"application/json"}})
	}
	want := shape("v7", "recent", later, purchase)
	for _, pair := range [][2]string{{purchase, fee}, {fee, purchase}, {later, purchase}} {
		if d := differences("", shape("v6", "recent", pair[0], pair[1]), want); len(d) != 0 {
			t.Errorf("舊版同毫秒的消費與手續費應能比對：%v", d)
		}
	}
	for name, other := range map[string]any{
		"時間不同":   shape("v6", "recent", purchase, later),
		"金額不同":   shape("v6", "recent", purchase, strings.Replace(fee, "12}", "13}", 1)),
		"新版順序錯誤": shape("v7", "recent", purchase, fee),
	} {
		if len(differences("", other, want)) == 0 {
			t.Error(name + "仍應報錯")
		}
	}
	for _, other := range []string{
		strings.Replace(fee, "buy", "wrong", 1),
		strings.Replace(fee, "2026-12-02", "2026-12-01", 1),
		strings.Replace(fee, `"is_fx_fee":1`, `"is_fx_fee":0`, 1),
	} {
		if len(differences("", shape("v6", "recent", purchase, other), shape("v7", "recent", other, purchase))) == 0 {
			t.Errorf("不符合連動條件的兩筆仍應檢查順序：%s", other)
		}
	}
	if len(differences("", shape("v6", "data", purchase, fee), shape("v7", "data", later, purchase))) == 0 {
		t.Error("不應改動其他清單的順序")
	}
}
