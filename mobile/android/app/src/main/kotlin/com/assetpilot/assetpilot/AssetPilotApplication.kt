package com.assetpilot.assetpilot

import android.app.Application

/** 收到通知時系統只會叫醒程序，不會打開畫面，所以 Firebase 要在這裡就準備好。 */
class AssetPilotApplication : Application() {
    override fun onCreate() {
        super.onCreate()
        PushNotifications.start(this)
    }
}
