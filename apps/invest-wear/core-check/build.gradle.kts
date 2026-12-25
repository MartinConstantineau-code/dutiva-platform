// The UniFFI-generated Kotlin, compiled for the JVM and run against the
// host build of the core. The Wear OS app compiles its generated Invest-only sibling.
//
//   cargo build -p dutiva-uniffi
//   DUTIVA_LIB_DIR=<cargo target>/debug ./gradlew :core-check:test

plugins {
    alias(libs.plugins.kotlin.jvm)
}

kotlin {
    jvmToolchain(25)
}

sourceSets {
    main {
        kotlin.srcDir("../../../bindings/uniffi/kotlin")
    }
}

dependencies {
    implementation(libs.jna)
    testImplementation(libs.kotlin.test)
    testImplementation(platform("org.junit:junit-bom:${libs.versions.junit.get()}"))
    testImplementation(libs.junit.jupiter)
    testRuntimeOnly(libs.junit.launcher)
}

val libDir =
    providers.environmentVariable("DUTIVA_LIB_DIR")
        .map { path ->
            val file = File(path)
            (if (file.isAbsolute) file else rootProject.file(path)).absoluteFile.path
        }
        .orElse(layout.projectDirectory.dir("../../../target/debug").asFile.path)

tasks.test {
    useJUnitPlatform()
    // Where JNA finds libdutiva_uniffi.so / .dylib / .dll.
    systemProperty("jna.library.path", libDir.get())
    // JNA loads the native library; Java 25 asks for that to be explicit.
    jvmArgs("--enable-native-access=ALL-UNNAMED")
    testLogging {
        events("passed", "failed")
        showStandardStreams = true
    }
}
