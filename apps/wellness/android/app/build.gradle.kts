import java.io.FileInputStream
import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// The upload key for release builds: never committed (key.properties and
// *.jks are ignored). Read from android/key.properties (storeFile,
// storePassword, keyAlias, keyPassword; storeFile absolute, or relative to
// android/app), or from the DUTIVA_UPLOAD_* environment variables on a
// build machine. Without one, a release build is signed with the debug key
// so `flutter run --release` still works, and says so: Play refuses it.
val upload = Properties().apply {
    val file = rootProject.file("key.properties")
    if (file.exists()) FileInputStream(file).use { load(it) }
    for ((env, key) in listOf(
        "DUTIVA_UPLOAD_STORE_FILE" to "storeFile",
        "DUTIVA_UPLOAD_STORE_PASSWORD" to "storePassword",
        "DUTIVA_UPLOAD_KEY_ALIAS" to "keyAlias",
        "DUTIVA_UPLOAD_KEY_PASSWORD" to "keyPassword",
    )) {
        System.getenv(env)?.let { setProperty(key, it) }
    }
}
val hasUploadKey = listOf("storeFile", "storePassword", "keyAlias", "keyPassword")
    .all { !upload.getProperty(it).isNullOrBlank() }

android {
    namespace = "ca.dutiva.dutiva_wellness"
    // At least 37: flutter_local_notifications and the androidx.core it
    // brings compile against it. Only the APIs the build sees; the
    // runtime behaviour follows targetSdk.
    compileSdk = maxOf(flutter.compileSdkVersion, 37)
    // Pinned to the NDK the Rust core is cross-compiled with (cargo-ndk),
    // so the app and dutiva-core link against the same toolchain.
    ndkVersion = "30.0.16248370"

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
        // flutter_local_notifications (the "tell me when a suggestion
        // waits" switch, ADR-0034) needs the Java library desugared.
        isCoreLibraryDesugaringEnabled = true
    }

    defaultConfig {
        // The store identity: permanent once published. Its own app, never
        // Invest's (ADR-0002: one account and one sandbox per product).
        applicationId = "ca.dutiva.wellness"
        // Android 8.0 and up: ML Kit's Prompt API (the on-device model,
        // ADR-0018) needs API 26 — same floor as Invest.
        minSdk = maxOf(flutter.minSdkVersion, 26)
        targetSdk = flutter.targetSdkVersion
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        // Optional local narrowing for emulator/debug work, e.g.
        // `./gradlew assembleDebug -PwellnessAbis=x86_64`; unset keeps the
        // shipped set (AGENTS.md: arm64-v8a and x86_64).
        (project.findProperty("wellnessAbis") as String?)?.let {
            ndk { abiFilters += it.split(',') }
        }
    }

    // June's on-demand packs, when settings.gradle.kts included them.
    if (rootProject.findProject(":june_model") != null) {
        assetPacks += listOf(":june_model", ":june_voice")
    }

    signingConfigs {
        if (hasUploadKey) {
            create("release") {
                storeFile = file(upload.getProperty("storeFile"))
                storePassword = upload.getProperty("storePassword")
                keyAlias = upload.getProperty("keyAlias")
                keyPassword = upload.getProperty("keyPassword")
            }
        }
    }

    buildTypes {
        release {
            signingConfig = if (hasUploadKey) {
                signingConfigs.getByName("release")
            } else {
                logger.warn(
                    "No upload key (android/key.properties or DUTIVA_UPLOAD_*): " +
                        "this release build is signed with the debug key and Play will refuse it.",
                )
                signingConfigs.getByName("debug")
            }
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
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")
    // Mira's bubble: NotificationCompat's bubble metadata and conversation
    // shortcuts. The version the plugins already resolve, so no second copy.
    implementation("androidx.core:core-ktx:1.18.0")
}
