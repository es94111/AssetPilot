package com.assetpilot.assetpilot

import com.google.firebase.messaging.FirebaseMessagingService
import com.google.firebase.messaging.RemoteMessage

/** 接收 FCM 送來的資料。內容見伺服器的 internal/push/fcm.go。 */
class PushMessagingService : FirebaseMessagingService() {
    override fun onRegistered(installationId: String) = PushNotifications.registered(installationId)

    override fun onMessageReceived(message: RemoteMessage) =
        PushNotifications.show(applicationContext, message.data)
}
