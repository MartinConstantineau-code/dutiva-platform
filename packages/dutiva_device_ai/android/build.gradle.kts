group = "ca.dutiva.dutiva_device_ai"
version = "1.0-SNAPSHOT"

buildscript {
    val kotlinVersion = "2.4.0"
    repositories {
        google()
        mavenCentral()
    }

    dependencies {
        classpath("com.android.tools.build:gradle:9.1.0")
        classpath("org.jetbrains.kotlin:kotlin-gradle-plugin:$kotlinVersion")
    }
}

allprojects {
    repositories {
        google()
        mavenCentral()
    }
}

plugins {
    id("com.android.library")
}

android {
    namespace = "ca.dutiva.dutiva_device_ai"

    compileSdk = 36

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    sourceSets {
        getByName("main") {
            java.srcDirs("src/main/kotlin")
        }
    }

    defaultConfig {
        // ML Kit's Prompt API needs API 26.
        minSdk = 26
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

dependencies {
    // Gemini Nano through AICore (ML Kit's Prompt API). Still beta on
    // 2026-11-21 (1.0.0-beta5 is the latest): pinned, and the app treats
    // any failure as "not on this device".
    implementation("com.google.mlkit:genai-prompt:1.0.0-beta5")
    // Gemma on the device: Google's LiteRT-LM runtime (latest, 0.19.1).
    implementation("com.google.ai.edge.litertlm:litertlm-android:0.19.1")
    // Off the main thread (latest stable).
    implementation("org.jetbrains.kotlinx:kotlinx-coroutines-android:1.11.0")
}
