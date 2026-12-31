package com.assetpilot.assetpilot

import org.junit.Assert.assertEquals
import org.junit.Test

class PushNotificationsTest {
    @Test
    fun opensOnlyPlainPageNames() {
        assertEquals("assetpilot://notification/accounts?tap=5", PushNotifications.linkOf("accounts", 5))
        for (bad in listOf(null, "", "../ledger", "a?token=x", "Accounts", "https://example.com", "a".repeat(31))) {
            assertEquals("assetpilot://notification/home?tap=5", PushNotifications.linkOf(bad, 5))
        }
    }

    @Test
    fun restoredAppDoesNotOpenTheSameNotificationAgain() {
        val link = PushNotifications.linkOf("budget", 5)
        assertEquals("從圖示回來", true, PushNotifications.alreadyOpened(link, restored = true))
        assertEquals("點通知打開", false, PushNotifications.alreadyOpened(link, restored = false))
        for (other in listOf(null, "", "assetpilot://transaction/new?type=expense", "https://asset.example.com/settings/ledgers?ledger=a")) {
            assertEquals(false, PushNotifications.alreadyOpened(other, restored = true))
        }
    }

    @Test
    fun restoredAppDoesNotOpenTheSameInviteAgain() {
        for (link in listOf(
            "https://asset.example.com/settings/ledgers?invite=" + "a".repeat(64),
            "https://asset.example.com/settings/ledgers?invited=1&openExternalBrowser=1",
            "assetpilot://ledger/invite?token=a",
        )) {
            assertEquals("從圖示回來", true, PushNotifications.alreadyOpened(link, restored = true))
            assertEquals("點連結打開", false, PushNotifications.alreadyOpened(link, restored = false))
        }
    }

    @Test
    fun unknownKindsUseTheOtherChannel() {
        for (known in listOf("bill_due", "budget_exceeded", "dividend", "ledger")) {
            assertEquals(known, PushNotifications.channelOf(known))
        }
        assertEquals("other", PushNotifications.channelOf("something_new"))
        assertEquals("other", PushNotifications.channelOf(null))
    }

    @Test
    fun registersOnlyAfterUnregisterFinished() {
        val log = mutableListOf<String>()
        val line = PushLine()
        var finished = {}
        line.register({ log += "first" }, { log += "never" })
        line.unregister { finished = it }
        line.register({ log += "second" }, { log += "never" })
        assertEquals("取消還沒做完，不能開始登記", listOf("first"), log)
        finished()
        assertEquals(listOf("first", "second"), log)
        finished() // 多叫一次也沒有影響
        line.register({ log += "third" }, { log += "never" })
        assertEquals(listOf("first", "second", "third"), log)
    }

    @Test
    fun turningOffAgainDropsTheQueuedRegister() {
        val log = mutableListOf<String>()
        val line = PushLine()
        val finished = mutableListOf<() -> Unit>()
        line.unregister { finished += it }
        line.register({ log += "started" }, { log += "dropped" })
        line.unregister { finished += it }
        assertEquals(listOf("dropped"), log)
        line.register({ log += "started" }, { log += "dropped" })
        finished[0]()
        assertEquals("兩次取消都要做完", listOf("dropped"), log)
        finished[1]()
        assertEquals(listOf("dropped", "started"), log)
    }

    @Test
    fun failedPreparationTellsTheReason() {
        val answers = mutableListOf<Pair<String?, String?>>()
        PushNotifications.expecting({ id, error -> answers += id to error }) { throw IllegalArgumentException("設定不對") }
        assertEquals(listOf(null to "設定不對"), answers)
    }
}
