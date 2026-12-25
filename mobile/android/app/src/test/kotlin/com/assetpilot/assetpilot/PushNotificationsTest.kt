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
    fun unknownKindsUseTheOtherChannel() {
        assertEquals("bill_due", PushNotifications.channelOf("bill_due"))
        assertEquals("other", PushNotifications.channelOf("something_new"))
        assertEquals("other", PushNotifications.channelOf(null))
    }
}
