# JNA reaches these by reflection; UniFFI's generated classes call through it.
-dontwarn java.awt.**
-keep class com.sun.jna.** { *; }
-keepclassmembers class * extends com.sun.jna.** { public *; }
-keep class ca.dutiva.core.** { *; }
