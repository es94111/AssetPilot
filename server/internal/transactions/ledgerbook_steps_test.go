package transactions_test

import (
	"encoding/json"
	"fmt"
	"slices"
)

func (b *book) send(method, url, body string) string {
	b.e.t.Helper()
	b.log = append(b.log, method+" "+url+" "+body)
	return b.e.ok(method, url, body)
}

// refused 送出不合理的修改，帳本不能有任何改變。
func (b *book) refused(method, url, body string) {
	b.e.t.Helper()
	b.log = append(b.log, "拒絕 "+method+" "+url+" "+body)
	if w := b.e.Do("u", method, url, body); w.Code != 400 && w.Code != 422 {
		b.bad("應該拒絕，得到 %d %s", w.Code, w.Body)
	}
}

func (b *book) json(v any) string {
	raw, err := json.Marshal(v)
	b.e.must(err)
	return string(raw)
}

// step 隨機執行一個操作，並用自己的規則更新帳本。
func (b *book) step() {
	every := func(*item) bool { return true }
	plain := func(v *item) bool { return !v.transfer() }
	switch b.r.IntN(12) {
	case 0, 1, 2:
		body, v, fee := b.form()
		b.log = append(b.log, "POST "+body)
		id := b.e.create(body).ID
		b.items[id] = &v
		b.setFee(id, fee)
	case 3:
		b.transfer()
	case 4, 5:
		for _, id := range b.ids(1, plain) {
			body, v, fee := b.form()
			b.send(b.pick("PUT", "PATCH"), path+"/"+id, body)
			v.linked = b.items[id].linked
			b.items[id] = &v
			b.setFee(id, fee)
		}
	case 6: // 修改轉帳其中一筆，另一筆的日期與金額要跟著改
		for _, id := range b.ids(1, (*item).transfer) {
			v, date, account, amount := b.items[id], b.date(), b.pick("bank", "cash", "card"), int64(1+b.r.IntN(900))
			peer := b.items[v.linked]
			body := fmt.Sprintf(`{"type":%q,"amount":%d,"date":%q,"accountId":%q}`, v.kind, amount, date, account)
			if account == peer.account {
				b.refused("PUT", path+"/"+id, body)
				continue
			}
			b.send("PUT", path+"/"+id, body)
			v.account, v.category = account, ""
			for _, leg := range []*item{v, peer} {
				leg.date, leg.twd, leg.original = date, amount, amount*100
			}
		}
	case 7, 8, 9:
		if ids := b.ids(1+b.r.IntN(6), every); len(ids) > 0 {
			b.batch(ids)
		}
	case 10:
		for _, id := range b.ids(1, every) {
			b.send("DELETE", path+"/"+id, "")
			b.remove([]string{id})
		}
	case 11:
		if ids := b.ids(1+b.r.IntN(3), every); len(ids) > 0 {
			b.send("POST", path+"/batch-delete", fmt.Sprintf(`{"ids":%s}`, b.json(ids)))
			b.remove(ids)
		}
	}
}

// transfer 從銀行或現金繳信用卡。
func (b *book) transfer() {
	from, amount, date := b.pick("bank", "cash"), int64(1+b.r.IntN(900)), b.date()
	type leg struct {
		ID string `json:"id"`
	}
	var p struct {
		TransferOut leg `json:"transferOut"`
		TransferIn  leg `json:"transferIn"`
	}
	b.e.must(json.Unmarshal([]byte(b.send("POST", path+"/transfer",
		fmt.Sprintf(`{"fromId":%q,"toId":"card","amount":%d,"date":%q}`, from, amount, date))), &p))
	out, in := p.TransferOut.ID, p.TransferIn.ID
	b.items[out] = &item{"transfer_out", "TWD", date, "", from, amount, amount * 100, false, false, in}
	b.items[in] = &item{"transfer_in", "TWD", date, "", "card", amount, amount * 100, false, false, out}
}

// batch 批次修改。手續費跟著原交易，轉帳的另一筆只有日期跟著改，轉帳沒有分類。
func (b *book) batch(ids []string) {
	patch, changes := map[string]string{}, []func(*item){}
	if b.r.IntN(2) == 0 {
		date := b.date()
		patch["date"] = date
		changes = append(changes, func(v *item) { v.date = date })
	}
	if b.r.IntN(2) == 0 {
		account := b.pick("bank", "cash", "usd", "card")
		patch["accountId"] = account
		changes = append(changes, func(v *item) { v.account = account })
	}
	if len(patch) == 0 || b.r.IntN(3) == 0 {
		category := b.pick("lunch", "dinner")
		patch["categoryId"] = category
		changes = append(changes, func(v *item) {
			if !v.transfer() {
				v.category = category
			}
		})
	}
	body := fmt.Sprintf(`{"ids":%s,"patch":%s}`, b.json(ids), b.json(patch))
	if len(patch) == 1 && patch["categoryId"] != "" && !slices.ContainsFunc(ids, func(id string) bool { return !b.items[id].transfer() }) {
		b.refused("POST", path+"/batch-update", body)
		return
	}
	for _, id := range ids { // 轉帳的兩筆不能在同一個帳戶，幣別也要相同
		if v, to := b.items[id], patch["accountId"]; to != "" && v.transfer() {
			if from := b.items[v.linked].account; from == to || to == "usd" || slices.Contains(ids, v.linked) {
				b.refused("POST", path+"/batch-update", body)
				return
			}
		}
	}
	b.send("POST", path+"/batch-update", body)
	for _, id := range ids {
		v := b.items[id]
		linked := b.items[v.linked]
		for _, change := range changes {
			change(v)
			if linked != nil && linked.fee {
				change(linked)
			}
		}
		if v.transfer() {
			linked.date = v.date
		}
	}
}
