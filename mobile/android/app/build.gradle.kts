import java.util.Properties
import java.io.FileInputStream

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Release signing config is read from android/key.properties when present
// (created by CI from secrets, or locally for a real release build). When it's
// absent the release build falls back to the debug key so `flutter run
// --release` and local dev keep working without a keystore.
val keystoreProperties = Properties()
val keystorePropertiesFile = rootProject.file("key.properties")
val hasReleaseKeystore = keystorePropertiesFile.exists()
if (hasReleaseKeystore) {
    keystoreProperties.load(FileInputStream(keystorePropertiesFile))
}

android {
    namespace = "com.assetpilot.assetpilot"
    // flutter_secure_storage 11 publishes Android API 37 metadata.
    compileSdk = 37
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.assetpilot.assetpilot"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        // sentry_flutter 10+ 要求 App minSdk >= API 26；取 Flutter 預設與 26 的較高者。
        minSdk = maxOf(26, flutter.minSdkVersion)
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName

        // Keep full native debug symbols in the AAB/intermediates so the
        // Sentry Dart plugin can upload ELF symbols for NDK crashes. Google
        // Play strips these from delivered splits; this does not increase
        // the installed app size.
        ndk {
            debugSymbolLevel = "FULL"
        }
    }

    signingConfigs {
        if (hasReleaseKeystore) {
            create("release") {
                storeFile = file(keystoreProperties["storeFile"] as String)
                storePassword = keystoreProperties["storePassword"] as String
                keyAlias = keystoreProperties["keyAlias"] as String
                keyPassword = keystoreProperties["keyPassword"] as String
            }
        }
    }

    buildTypes {
        release {
            // Use the fixed release keystore when configured (CI writes
            // key.properties from secrets), else the debug key so local release
            // builds still work without a keystore.
            signingConfig = if (hasReleaseKeystore) {
                signingConfigs.getByName("release")
            } else {
                signingConfigs.getByName("debug")
            }
            // R8 must run for release builds so mapping.txt is produced and
            // uploaded to Sentry (assetpilot-app) by sentry_dart_plugin.
            // Resource shrinking is enabled with it; widget layouts and
            // locale config are referenced from the manifest/resources.
            isMinifyEnabled = true
            isShrinkResources = true
            // Explicit so proguard-rules.pro (WorkManager/Room keep rule) is
            // guaranteed to apply regardless of Flutter's own default shrink config.
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro",
            )
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}

dependencies {
    // Play Integrity API：登入／註冊時取得裝置/App 完整性 token（classic / nonce 流程）
    implementation("com.google.android.play:integrity:1.6.0")
    // 桌面小工具需在 App 關閉後仍定期抓取最新金額；WorkManager 由 Android
    // 依電量與網路狀態批次執行，避免自建常駐服務。
    implementation("androidx.work:work-runtime-ktx:2.12.0")

    testImplementation("junit:junit:4.13.2")
    testImplementation("org.json:json:20260814")
}
