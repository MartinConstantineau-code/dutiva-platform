plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "ca.dutiva.dutiva_wellness"
    compileSdk = flutter.compileSdkVersion
    // Pinned to the NDK the Rust core is cross-compiled with (cargo-ndk),
    // so the app and dutiva-core link against the same toolchain.
    ndkVersion = "30.0.16248370"

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // The store identity: permanent once published. Its own app, never
        // Invest's (ADR-0002: one account and one sandbox per product).
        applicationId = "ca.dutiva.wellness"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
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

    buildTypes {
        release {
            // TODO: Add your own signing config for the release build.
            // Signing with the debug keys for now, so `flutter run --release` works.
            signingConfig = signingConfigs.getByName("debug")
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
    // Mira's bubble: NotificationCompat's bubble metadata and conversation
    // shortcuts. The version the plugins already resolve, so no second copy.
    implementation("androidx.core:core-ktx:1.18.0")
}
