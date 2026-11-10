// Dutiva Invest for Wear OS: a native Kotlin client over the Rust core
// through UniFFI (ADR-0001, section 6).
//
//   :core-check  the generated Kotlin bindings, run on the JVM against the
//                host build of the core (any machine with a JDK and Rust)
//   :app         the Wear OS app (needs the Android SDK)

pluginManagement {
    repositories {
        google()
        mavenCentral()
        gradlePluginPortal()
    }
}

dependencyResolutionManagement {
    repositoriesMode.set(RepositoriesMode.FAIL_ON_PROJECT_REPOS)
    repositories {
        google()
        mavenCentral()
    }
}

rootProject.name = "dutiva-invest-wear"

include(":core-check")

// The Wear OS app only where an Android SDK is present, so the binding
// check also runs on a plain JDK machine (CI, WSL).
val sdkDir =
    System.getenv("ANDROID_HOME")
        ?: file("local.properties").takeIf { it.exists() }?.readLines()
            ?.firstOrNull { it.startsWith("sdk.dir=") }?.substringAfter("=")
if (sdkDir != null && file(sdkDir).exists()) include(":app")
