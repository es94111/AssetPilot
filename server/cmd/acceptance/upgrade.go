package main

import "time"

// startupTables 是每次啟動都會更新的資料表，不算使用者的資料：Go 的版本紀錄，以及執行個體的回報時間。
var startupTables = []string{"goose_db_version", "keyring_rotation_instances"}

// checkUpgrade 用 v6 建立資料，直接換成 v7，再換回 v6。三個版本使用同一個資料庫與磁碟區。
func checkUpgrade(l *lab) {
	db := l.postgres("postgres", postgres17)
	mounts := []string{"--volume", l.volume("data") + ":/app/data", "--volume", l.volume("uploads") + ":/app/uploads"}

	old := l.startApp("app-v6", l.v6, db, mounts...)
	key := old.setup()
	old.login(key)
	picture := photo(600)
	photos := map[string][]byte{old.upload(old.addTransaction("v6 新增的交易"), picture): picture}
	notes := []string{"v6 新增的交易"}
	old.stop()
	columns := db.columns("assetpilot")
	before := db.contentsOf("assetpilot", columns)

	verify := func(a *app, name string) {
		a.waitReady(2 * time.Minute)
		for path, want := range photos {
			a.checkPhoto(path, want) // 沿用前一個版本的登入狀態
		}
		a.login(key)
		for _, note := range notes {
			l.check(a.hasTransaction(note), "%s 看不到「%s」", name, note)
		}
		note := name + " 新增的交易"
		photos[a.upload(a.addTransaction(note), picture)] = picture
		notes = append(notes, note)
	}

	current := l.startApp("app-v7", l.image, db, mounts...)
	current.cookie = old.cookie
	current.waitReady(2 * time.Minute)
	current.stop()
	tables, rows := l.same("換成 v7 啟動後", db.contentsOf("assetpilot", columns), before, startupTables...)
	l.say("換成 v7 啟動並停止後，%d 張資料表、%d 筆資料原本的欄位和 v6 停止時完全相同", tables, rows)
	current.start()
	verify(current, "v7")
	took, code := current.stop()
	l.check(code == "0", "v7 停止後的結束代碼是 %s", code)
	l.say("v7 沿用 v6 的登入、Passkey、交易與照片，並可新增，停止花了 %.1f 秒", took.Seconds())

	back := &app{container: old.container, db: db, cookie: current.cookie}
	back.start()
	verify(back, "退回的 v6")
	back.stop()
	l.say("退回 v6 後可以讀寫，v7 新增的交易與照片都在")

	current.cookie = back.cookie
	current.start()
	verify(current, "再次升級的 v7")
	l.say("再換回 v7 也正常，共 %d 筆交易、%d 張照片", len(notes), len(photos))
}
