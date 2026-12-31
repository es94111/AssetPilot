package com.assetpilot.assetpilot

import android.Manifest
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.content.ContextCompat
import com.google.firebase.FirebaseApp
import com.google.firebase.FirebaseOptions
import com.google.firebase.installations.FirebaseInstallations
import com.google.firebase.messaging.FirebaseMessaging

/** 登記排在取消登記後面。只在主執行緒使用。 */
internal class PushLine {
    private class Waiting(val start: () -> Unit, val dropped: () -> Unit)

    private var leaving = 0
    private val queue = mutableListOf<Waiting>()

    /** 沒有取消在進行就馬上 [start]，不然等它做完。等的時候又取消了就是 [dropped]。 */
    fun register(start: () -> Unit, dropped: () -> Unit) {
        if (leaving == 0) start() else queue.add(Waiting(start, dropped))
    }

    /** [work] 做完要呼叫交給它的函式。還在排隊的登記都不算了。 */
    fun unregister(work: (() -> Unit) -> Unit) {
        take().forEach { it.dropped() }
        leaving++
        var done = false
        fun finished() {
            if (done) return
            done = true
            if (--leaving == 0) take().forEach { it.start() }
        }
        try {
            work(::finished)
        } catch (e: Exception) {
            finished()
            throw e
        }
    }

    private fun take() = queue.toList().also { queue.clear() }
}

/**
 * 手機通知：向 Google 登記這支手機，以及把收到的資料變成通知。
 *
 * Firebase 的設定由網站提供（GET /api/push/device），不是寫死在 App 裡，
 * 所以自己架站的人也能用自己的 Firebase 專案。設定存在手機上，
 * 沒有打開 App 時收到通知也用得到。
 */
object PushNotifications {
    private const val PREFERENCES = "assetpilot_push"
    private const val ON = "on"
    private const val ASKED = "asked"
    private const val TURNED_OFF = "通知已經關掉"
    private val OPTIONS = listOf("projectId", "appId", "apiKey", "senderId")

    private val main by lazy { Handler(Looper.getMainLooper()) }

    /** 等著拿識別碼的人。只在主執行緒使用。 */
    private val waiting = mutableListOf<(String?, String?) -> Unit>()

    private fun preferences(context: Context) =
        context.getSharedPreferences(PREFERENCES, Context.MODE_PRIVATE)

    /** 程序啟動時呼叫。沒有打開過通知時什麼都不做。 */
    fun start(context: Context) {
        val saved = preferences(context)
        if (!saved.getBoolean(ON, false)) return
        val options = OPTIONS.associateWith { saved.getString(it, null).orEmpty() }
        if (options.values.none { it.isEmpty() }) prepare(context, options)
    }

    /** 用 [options] 初始化 Firebase。換了專案時，要先拿掉舊的。 */
    private fun prepare(context: Context, options: Map<String, String>) {
        val current = FirebaseApp.getApps(context).firstOrNull { it.name == FirebaseApp.DEFAULT_APP_NAME }
        if (current != null) {
            if (current.options.applicationId == options["appId"] && current.options.apiKey == options["apiKey"]) return
            current.delete()
        }
        FirebaseApp.initializeApp(
            context,
            FirebaseOptions.Builder()
                .setProjectId(options.getValue("projectId"))
                .setApplicationId(options.getValue("appId"))
                .setApiKey(options.getValue("apiKey"))
                .setGcmSenderId(options.getValue("senderId"))
                .build(),
        )
    }

    private val line = PushLine()

    /**
     * 登記這支手機。[done] 得到識別碼，或是失敗的原因。
     *
     * 上一次的取消還沒做完時要排隊：Google 做完才刪掉舊的識別碼，
     * 現在登記會拿到舊的，然後馬上失效。
     */
    fun register(context: Context, options: Map<String, String>, done: (String?, String?) -> Unit) {
        if (OPTIONS.any { options[it].isNullOrEmpty() }) return done(null, "缺少 Firebase 設定")
        line.register(start = { begin(context, options, done) }, dropped = { done(null, TURNED_OFF) })
    }

    private fun begin(context: Context, options: Map<String, String>, done: (String?, String?) -> Unit) =
        expecting(done) {
            prepare(context, options)
            preferences(context).edit().apply {
                OPTIONS.forEach { putString(it, options[it]) }
                putBoolean(ON, true)
            }.apply()
            createChannels(context)
            // 識別碼由 PushMessagingService.onRegistered 送回來，這裡只知道有沒有失敗。
            FirebaseMessaging.getInstance().register()
                .addOnFailureListener { finish(null, it.message ?: "Google 沒有回應") }
                .addOnSuccessListener { main.postDelayed(::askInstallation, 5_000) }
        }

    /** 先記下 [done] 才做 [work]，準備時就出錯的原因也要送得回去。 */
    internal fun expecting(done: (String?, String?) -> Unit, work: () -> Unit) {
        waiting.add(done)
        try {
            work()
        } catch (e: Exception) {
            finish(null, e.message ?: "無法啟用通知")
        }
    }

    /** 已經登記好，識別碼卻沒有送回來時，直接問 Firebase。兩邊是同一個值。 */
    private fun askInstallation() {
        if (waiting.isEmpty()) return
        FirebaseInstallations.getInstance().id
            .addOnSuccessListener { finish(it, null) }
            .addOnFailureListener { finish(null, it.message ?: "Google 沒有回應") }
    }

    fun registered(installationId: String) {
        main.post { finish(installationId, null) }
    }

    private fun finish(id: String?, error: String?) {
        val callbacks = waiting.toList()
        waiting.clear()
        callbacks.forEach { it(id, error) }
    }

    /** 關掉通知或登出時呼叫。先記下已經關掉，連不上 Google 時也不會再顯示。 */
    fun unregister(context: Context) {
        val saved = preferences(context)
        val wasOn = saved.getBoolean(ON, false)
        saved.edit().putBoolean(ON, false).apply()
        NotificationManagerCompat.from(context).cancelAll()
        // 還在等識別碼的不用等了，晚到的不能算到下一次登記。
        finish(null, TURNED_OFF)
        line.unregister { finished ->
            if (wasOn && FirebaseApp.getApps(context).isNotEmpty()) {
                // 沒有成功也算做完：舊的識別碼還在，可以接著用。
                FirebaseMessaging.getInstance().unregister().addOnCompleteListener { finished() }
            } else {
                finished()
            }
        }
    }

    /** granted：會顯示。unknown：還沒問過。denied：使用者不要，只能到系統設定打開。 */
    fun permission(context: Context): String = when {
        allowed(context) -> "granted"
        needsPermission && !hasPermission(context) && !preferences(context).getBoolean(ASKED, false) -> "unknown"
        else -> "denied"
    }

    fun asked(context: Context) = preferences(context).edit().putBoolean(ASKED, true).apply()

    val needsPermission get() = Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU

    fun hasPermission(context: Context) = !needsPermission ||
        ContextCompat.checkSelfPermission(context, Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED

    fun allowed(context: Context) =
        hasPermission(context) && NotificationManagerCompat.from(context).areNotificationsEnabled()

    fun settings(context: Context): Intent = Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS)
        .putExtra(Settings.EXTRA_APP_PACKAGE, context.packageName)
        .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)

    fun show(context: Context, data: Map<String, String>) {
        // 登出後還在路上的通知不能顯示。
        if (!preferences(context).getBoolean(ON, false) || !allowed(context)) return
        val title = data["title"].orEmpty()
        val body = data["body"].orEmpty()
        if (title.isEmpty() && body.isEmpty()) return
        createChannels(context)
        val channel = channelOf(data["channel"])
        val tag = data["tag"].orEmpty().ifEmpty { channel }
        val open = Intent(Intent.ACTION_VIEW, Uri.parse(linkOf(data["target"], System.currentTimeMillis())), context, MainActivity::class.java)
            .addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP)
        fun build(title: String, body: String): NotificationCompat.Builder =
            NotificationCompat.Builder(context, channel)
                .setSmallIcon(R.drawable.ic_notification)
                .setColor(COLOR)
                .setContentTitle(title)
                .setContentText(body)
        val notification: Notification = build(title, body)
            .setStyle(NotificationCompat.BigTextStyle().bigText(body))
            .setContentIntent(
                PendingIntent.getActivity(
                    context,
                    tag.hashCode(),
                    open,
                    PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
                ),
            )
            .setAutoCancel(true)
            // 鎖定畫面設成隱藏內容時，只說有一則通知。
            .setVisibility(NotificationCompat.VISIBILITY_PRIVATE)
            .setPublicVersion(build(context.getString(R.string.app_name), context.getString(R.string.push_hidden)).build())
            .build()
        try {
            NotificationManagerCompat.from(context).notify(tag, 1, notification)
        } catch (_: SecurityException) {
            // 檢查之後權限剛好被收回。
        }
    }

    /** 首頁天空的深藍，見 shared/design/tokens.json 的 text。 */
    private const val COLOR = 0xFF11263B.toInt()

    private val CHANNELS = mapOf(
        "bill_due" to R.string.push_channel_bill,
        "budget_exceeded" to R.string.push_channel_budget,
        "dividend" to R.string.push_channel_dividend,
        "ledger" to R.string.push_channel_ledger,
        "other" to R.string.push_channel_other,
    )

    /** 之後的伺服器可能送來這一版不認得的種類。 */
    fun channelOf(name: String?): String = if (name in CHANNELS) name!! else "other"

    /** 點下去要打開的頁面。只接受小寫英文，其他一律打開首頁。能打開哪些頁由 Dart 決定。 */
    fun linkOf(target: String?, now: Long): String {
        val page = target?.takeIf { it.matches(Regex("[a-z]{1,30}")) } ?: "home"
        return "$LINK$page?tap=$now"
    }

    /**
     * 這個連結上次打開 App 時就處理過了：點過的通知，或帳本邀請。[restored] 是系統正在還原被收掉的畫面。
     * 還沒回覆的邀請在首頁看得到，不必靠連結再打開一次。
     */
    fun alreadyOpened(link: String?, restored: Boolean): Boolean =
        restored && (link.orEmpty().startsWith(LINK) || INVITE.containsMatchIn(link.orEmpty()))

    private const val LINK = "assetpilot://notification/"

    /** 信裡的 /settings/ledgers?invite=…、擁有者自己傳的 ?invited=1，和 assetpilot://ledger/invite。 */
    private val INVITE = Regex("""[?&]invited?=|^assetpilot://ledger/invite""")

    private fun createChannels(context: Context) {
        val manager = context.getSystemService(NotificationManager::class.java) ?: return
        manager.createNotificationChannels(
            CHANNELS.map { (id, name) ->
                NotificationChannel(id, context.getString(name), NotificationManager.IMPORTANCE_DEFAULT)
            },
        )
    }
}
