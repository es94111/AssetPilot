package main

import (
	"fmt"
	"slices"
	"strings"
	"time"
)

const scheduleInterval = 24 * time.Hour

// 備份時段從臺北零點起算。要留時間給重啟、備份與下一輪檢查，
// 否則途中真的跨入新時段，第二份正確的備份也會被當成重複執行。
func scheduleDelay(now time.Time) time.Duration {
	local := now.Add(8 * time.Hour)
	elapsed := local.Sub(local.Truncate(scheduleInterval))
	if elapsed < time.Second {
		return time.Second - elapsed
	}
	if remaining := scheduleInterval - elapsed; remaining < 5*time.Minute {
		return remaining + time.Second
	}
	return 0
}

// checkSchedule 檢查兩個執行個體同時跨過備份時段，只會產生一份。
func checkSchedule(l *lab) {
	st := l.startStation(postgres17)
	second := l.startApp("app-second", l.image, st.db, slices.Concat(st.mounts[:4], []string{"--volume", l.volume("tmp-second") + ":/tmp"}, st.s3.environment())...)
	second.cookie = st.cookie
	second.waitReady(time.Minute)
	if delay := scheduleDelay(time.Now()); delay > 0 {
		l.say("避開備份時段交界，等待 %s", delay)
		select {
		case <-l.ctx.Done():
			l.fail("已中斷")
		case <-time.After(delay):
		}
	}
	st.api("PUT", "/api/database/restic", 200, fields{"enabled": true, "intervalHours": int(scheduleInterval / time.Hour), "retentionDays": 14, "minimumSnapshots": 8})
	l.check(st.db.query("assetpilot", "SELECT count(*) FROM restic_backup_runs") == "0", "剛啟用時不該補做這個時段的備份")
	st.stop()
	second.stop()
	// 改成上個時段就已啟用，兩邊一啟動都會看到這個時段還沒有備份，等於同時跨過臺北零點。
	st.db.query("assetpilot", "UPDATE restic_backup_settings SET schedule_started_at = 0")
	l.docker("start", st.name, second.name)
	st.refresh()
	second.refresh()
	st.waitReady(time.Minute)
	second.waitReady(time.Minute)
	ran := map[string]bool{}
	l.eventually(3*time.Minute, "排程的備份完成", func() bool {
		for _, a := range []*app{st.app, second} {
			if strings.Contains(a.processes(), "restic") {
				ran[a.name] = true
			}
		}
		return st.db.query("assetpilot", "SELECT string_agg(status, ',') FROM restic_backup_runs") == "success"
	})
	st.settled()
	second.settled()
	// 每 30 秒檢查一次，多等一輪確認另一邊不會再做一次。
	time.Sleep(32 * time.Second)
	runs := st.db.query("assetpilot", "SELECT count(*) || ' ' || min(source) || ' ' || min(status) FROM restic_backup_runs")
	l.check(runs == "1 scheduled success", "執行紀錄是 %s", runs)
	st.s3.checkRepository(1)
	l.check(len(ran) == 1, "有 %d 個執行個體執行了 restic", len(ran))
	l.say("兩個執行個體同時跨過時段：只有一個執行，紀錄與快照都是 1 份")
}

// checkRetention 補上 12 份較舊的快照，每份都有成功紀錄，另加 1 份沒有紀錄的，再把保留條件調小。
func checkRetention(l *lab) {
	st := l.startStation(postgres17)
	settings := fields{"enabled": false, "intervalHours": 1, "retentionDays": 3650, "minimumSnapshots": 8}
	st.api("PUT", "/api/database/restic", 200, settings)
	newest := st.backup().SnapshotID
	ages := []int{1, 2, 3, 4, 5, 6, 7, 20, 21, 22, 23, 24} // 天
	expected := map[string]bool{newest: true}
	add := func(days int, tags string) string {
		at := time.Now().UTC().AddDate(0, 0, -days).Format(time.DateTime)
		st.s3.restic("backup", "--host", "assetpilot", "--tag", tags, "--time", at, "/app/changelog.json")
		list := st.s3.snapshots()
		i := slices.IndexFunc(list, func(s snapshot) bool { return slices.Equal(s.Tags, strings.Split(tags, ",")) })
		l.check(i >= 0, "找不到剛建立的快照")
		return list[i].ID
	}
	ids := map[int]string{}
	for i, days := range ages {
		run := fmt.Sprintf("00000000-0000-4000-8000-%012d", i)
		ids[days] = add(days, "assetpilot-verified,assetpilot-run-"+run)
		at := time.Now().AddDate(0, 0, -days).UnixMilli()
		st.db.query("assetpilot", fmt.Sprintf(`INSERT INTO restic_backup_runs (id, source, status, requested_at, started_at, finished_at, snapshot_id)
			VALUES ('%s', 'manual', 'success', %[2]d, %[2]d, %[2]d, '%[3]s')`, run, at, ids[days]))
	}
	orphan := add(400, "assetpilot-verified,assetpilot-run-ffffffff-ffff-4fff-8fff-ffffffffffff")
	expected[orphan] = true

	latest := st.backup()
	expected[latest.SnapshotID] = true
	l.check(len(st.s3.snapshots()) == len(ages)+3, "保留 3650 天時不該刪除任何快照")

	settings["retentionDays"] = 5
	st.api("PUT", "/api/database/restic", 200, settings)
	expected[st.backup().SnapshotID] = true
	// 最新 8 份一定保留：3 份新的，加上 1 到 5 天前的。6 天以前的都超過 5 天。
	for _, days := range ages[:5] {
		expected[ids[days]] = true
	}
	var wrong []string
	list := st.s3.checkRepository(len(expected))
	for _, s := range list {
		if !expected[s.ID] {
			wrong = append(wrong, s.ID)
		}
	}
	l.check(len(wrong) == 0, "刪錯快照，不該留下的還在：%v", wrong)
	l.say("保留天數改成 5 天、至少 8 份：從 %d 份減為 %d 份，只刪除 6 天以前的，沒有紀錄的快照保留", len(ages)+4, len(list))
}
