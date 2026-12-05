import java.io.FileInputStream
import java.util.Properties

// Dutiva Invest for Wear OS. Kotlin + Compose for Wear OS over the Rust
// core (UniFFI). AGP 9 compiles Kotlin itself; only the Compose compiler
// plugin is applied.

plugins {
    alias(libs.plugins.android.application)
    alias(libs.plugins.kotlin.compose)
}


// The upload key, as the phone apps read it (apps/invest/android/app/
// build.gradle.kts): this project's key.properties or the DUTIVA_UPLOAD_*
// environment variables. Never committed.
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
    namespace = "ca.dutiva.invest.wear"
    // The latest platform (37.2): current androidx releases require it.
    compileSdk {
        version = release(37) { minorApiLevel = 2 }
    }

    defaultConfig {
        applicationId = "ca.dutiva.invest.wear"
        // Wear OS 4 and later.
        minSdk = 33
        targetSdk = 37
        versionCode = 1
        versionName = "0.1.0"
        // Watches ship 64- and 32-bit ARM; x86_64 is the emulator.
        ndk { abiFilters += listOf("arm64-v8a", "armeabi-v7a", "x86_64") }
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
            // The same upload key as the phone apps. Without one the APK
            // stays unsigned.
            if (hasUploadKey) signingConfig = signingConfigs.getByName("release")
            isMinifyEnabled = true
            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"), "proguard-rules.pro")
        }
    }

    sourceSets {
        getByName("main") {
            // The same generated bindings :core-check runs on the JVM.
            kotlin.directories += "../../../bindings/uniffi/kotlin-invest"
            // The design tokens, generated from packages/dutiva_design/tokens.
            kotlin.directories += "../../../packages/dutiva_design/native/kotlin"
            // The strings, generated from packages/dutiva_l10n by tool/gen_strings.dart.
            res.directories += "../../../packages/dutiva_l10n/native/android/invest"
            jniLibs.directories += layout.buildDirectory.dir("rustJniLibs").get().asFile.path
        }
    }

    buildFeatures { compose = true }
}

kotlin {
    jvmToolchain(25)
}

dependencies {
    // JNA as an Android archive: it carries its own per-ABI libjnidispatch.
    implementation("${libs.jna.get()}@aar")
    implementation(libs.coroutines.android)
    implementation(libs.activity.compose)
    implementation(libs.lifecycle.runtime.compose)
    implementation(libs.lifecycle.viewmodel.compose)
    implementation(libs.wear.compose.material3)
    implementation(libs.wear.compose.foundation)
    implementation(libs.wear.compose.navigation)
    implementation(libs.compose.ui.tooling.preview)
    debugImplementation(libs.compose.ui.tooling)
    // On Android, kotlin.test needs its JUnit 5 adapter named.
    testImplementation(libs.kotlin.test.junit5)
    testImplementation(platform("org.junit:junit-bom:${libs.versions.junit.get()}"))
    testImplementation(libs.junit.jupiter)
    testRuntimeOnly(libs.junit.launcher)
}

tasks.withType<Test>().configureEach { useJUnitPlatform() }

// The core for each watch ABI, built with cargo-ndk into build/rustJniLibs.
val repoRoot = rootDir.resolve("../..")
val rustJniLibs = layout.buildDirectory.dir("rustJniLibs")
val cargoNdk = tasks.register<Exec>("cargoNdk") {
    description = "Builds libdutiva_uniffi.so for every watch ABI."
    workingDir = repoRoot
    inputs.dir(repoRoot.resolve("core"))
    inputs.dir(repoRoot.resolve("bindings/uniffi/src"))
    outputs.dir(rustJniLibs)
    commandLine(
        "cargo", "ndk",
        "-t", "arm64-v8a", "-t", "armeabi-v7a", "-t", "x86_64",
        "-P", "33",
        "-o", rustJniLibs.get().asFile.path,
        "build", "-p", "dutiva-uniffi", "--release",
        "--no-default-features", "--features", "invest,preview",
    )
}
tasks.named("preBuild") { dependsOn(cargoNdk) }
