package com.assetpilot.assetpilot

import android.Manifest
import android.app.LocaleManager
import android.content.ClipData
import android.content.ClipDescription
import android.content.ClipboardManager
import android.content.Intent
import android.os.Build
import android.os.Bundle
import android.os.LocaleList
import android.os.PersistableBundle
import android.view.WindowManager
import androidx.activity.result.contract.ActivityResultContracts
import com.google.android.play.core.integrity.IntegrityManagerFactory
import com.google.android.play.core.integrity.IntegrityTokenRequest
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.util.TimeZone

class MainActivity : FlutterFragmentActivity() {
    private val channelName = "assetpilot/play_integrity"
    private val widgetChannelName = "assetpilot/widgets"
    private val pushChannelName = "assetpilot/push"

    /** 要和 Activity 一起建立，系統才能把選好的檔案送回來。 */
    private val files = FileExchange(this)

    /** 等著使用者回答要不要允許通知。 */
    private var permissionAnswer: MethodChannel.Result? = null
    private val askNotifications = registerForActivityResult(ActivityResultContracts.RequestPermission()) {
        permissionAnswer?.success(PushNotifications.allowed(this))
        permissionAnswer = null
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            getSystemService(LocaleManager::class.java)?.let { localeManager ->
                val locales = localeManager.applicationLocales
                if (!locales.isEmpty && locales.toLanguageTags() != "zh-Hant-TW") {
                    localeManager.applicationLocales = LocaleList.forLanguageTags("zh-Hant-TW")
                }
            }
        }
        // 系統收掉 App 後，從圖示再打開時會拿到上次的 intent。那則通知或邀請已經看過，換成一般的打開。
        // 這時才點的新連結走 onNewIntent，不受影響。
        if (PushNotifications.alreadyOpened(intent?.dataString, restored = savedInstanceState != null)) {
            intent = Intent(Intent.ACTION_MAIN).setClass(this, MainActivity::class.java)
        }
        super.onCreate(savedInstanceState)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName).setMethodCallHandler { call, result ->
            when (call.method) {
                "requestToken" -> {
                    val nonce = call.argument<String>("nonce")
                    if (nonce.isNullOrEmpty()) {
                        result.error("INVALID_NONCE", "nonce 為必填", null)
                    } else {
                        requestIntegrityToken(nonce, result)
                    }
                }
                else -> result.notImplemented()
            }
        }
        // 這支手機在哪個時區，以及指定的時區現在和 UTC 差幾秒。Dart 端在 lib/platform/device_zone.dart。
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "assetpilot/zone").setMethodCallHandler { call, result ->
            // 不認得的代號會被當成 GMT，要自己分出來。
            val asked = (call.arguments as? String)?.takeIf { it in TimeZone.getAvailableIDs() }?.let(TimeZone::getTimeZone)
            result.success(
                mapOf(
                    "local" to TimeZone.getDefault().id,
                    "seconds" to asked?.let { it.getOffset(System.currentTimeMillis()) / 1000 },
                ),
            )
        }
        // 顯示密鑰和復原碼時用。Dart 端在 lib/platform/private_screen.dart。
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "assetpilot/private").setMethodCallHandler { call, result ->
            when (call.method) {
                "protect" -> {
                    if (call.arguments == true) {
                        window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
                    } else {
                        window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
                    }
                    result.success(null)
                }
                "copy" -> try {
                    copyPrivate(call.arguments as String)
                    result.success(null)
                } catch (error: RuntimeException) {
                    result.error("COPY_FAILED", error.javaClass.simpleName, null)
                }
                else -> result.notImplemented()
            }
        }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, pushChannelName).setMethodCallHandler { call, result ->
            when (call.method) {
                "status" -> result.success(PushNotifications.permission(this))
                "request" -> requestNotifications(result)
                "register" -> {
                    val options = (call.arguments as? Map<*, *>).orEmpty()
                        .entries.associate { "${it.key}" to "${it.value ?: ""}" }
                    PushNotifications.register(applicationContext, options) { id, error ->
                        if (id != null) result.success(id) else result.error("REGISTER_FAILED", error, null)
                    }
                }
                "unregister" -> {
                    PushNotifications.unregister(applicationContext)
                    result.success(null)
                }
                "openSettings" -> {
                    startActivity(PushNotifications.settings(this))
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "assetpilot/files").setMethodCallHandler(files)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, widgetChannelName).setMethodCallHandler { call, result ->
            when (call.method) {
                "updateDashboard" -> {
                    val args = call.arguments as? Map<*, *> ?: emptyMap<String, Any?>()
                    AssetPilotWidgetStore.writeDashboard(applicationContext, args)
                    AssetPilotWidgetStore.updateAllWidgets(applicationContext)
                    AssetPilotWidgetStore.scheduleBackgroundSync(applicationContext)
                    result.success(null)
                }
                "updatePortfolio" -> {
                    val args = call.arguments as? Map<*, *> ?: emptyMap<String, Any?>()
                    AssetPilotWidgetStore.writePortfolio(applicationContext, args)
                    AssetPilotWidgetStore.updateAllWidgets(applicationContext)
                    result.success(null)
                }
                "updateBudgetAlerts" -> {
                    val args = call.arguments as? Map<*, *> ?: emptyMap<String, Any?>()
                    AssetPilotWidgetStore.writeBudgetAlerts(applicationContext, args)
                    AssetPilotWidgetStore.updateAllWidgets(applicationContext)
                    result.success(null)
                }
                "updateRecurringReminders" -> {
                    val args = call.arguments as? Map<*, *> ?: emptyMap<String, Any?>()
                    AssetPilotWidgetStore.writeRecurringReminders(applicationContext, args)
                    AssetPilotWidgetStore.updateAllWidgets(applicationContext)
                    result.success(null)
                }
                "clearDashboard" -> {
                    AssetPilotWidgetStore.cancelBackgroundSync(applicationContext)
                    AssetPilotWidgetStore.clearDashboard(applicationContext)
                    AssetPilotWidgetStore.updateAllWidgets(applicationContext)
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    /** 標成敏感內容，系統複製後的預覽才會遮住。Android 13 以前沒有預覽，標了也沒關係。 */
    private fun copyPrivate(text: String) {
        val clip = ClipData.newPlainText("AssetPilot", text)
        clip.description.extras = PersistableBundle().apply { putBoolean(ClipDescription.EXTRA_IS_SENSITIVE, true) }
        getSystemService(ClipboardManager::class.java).setPrimaryClip(clip)
    }

    private fun requestNotifications(result: MethodChannel.Result) {
        if (!PushNotifications.needsPermission || PushNotifications.hasPermission(this)) {
            return result.success(PushNotifications.allowed(this))
        }
        permissionAnswer?.success(false)
        permissionAnswer = result
        PushNotifications.asked(this)
        askNotifications.launch(Manifest.permission.POST_NOTIFICATIONS)
    }

    private fun requestIntegrityToken(nonce: String, result: MethodChannel.Result) {
        try {
            val manager = IntegrityManagerFactory.create(applicationContext)
            // Classic 請求：以 nonce 綁定本次挑戰。本 App 透過 Play 發佈並已連結
            // Google Cloud 專案，故可省略 cloud project number；若改為 sideload 發佈，
            // 需在此呼叫 .setCloudProjectNumber(<PROJECT_NUMBER>)。
            val request = IntegrityTokenRequest.builder()
                .setNonce(nonce)
                .build()
            manager.requestIntegrityToken(request)
                .addOnSuccessListener { response ->
                    result.success(response.token())
                }
                .addOnFailureListener { e ->
                    result.error("INTEGRITY_FAILED", e.message, null)
                }
        } catch (e: Exception) {
            result.error("INTEGRITY_EXCEPTION", e.message, null)
        }
    }
}
