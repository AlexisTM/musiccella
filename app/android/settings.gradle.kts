pluginManagement {
    val flutterSdkPath =
        run {
            val properties = java.util.Properties()
            file("local.properties").inputStream().use { properties.load(it) }
            val flutterSdkPath = properties.getProperty("flutter.sdk")
            require(flutterSdkPath != null) { "flutter.sdk not set in local.properties" }
            flutterSdkPath
        }

    includeBuild("$flutterSdkPath/packages/flutter_tools/gradle")
    // Shared Android config, AGP and Kotlin versions: the flauk checkout this app sits in.
    includeBuild(
        generateSequence(settingsDir) { it.parentFile }
            .map { it.resolve("android/build-logic") }
            .firstOrNull { it.resolve("settings.gradle.kts").isFile }?.path
            ?: error("flauk not found above $settingsDir: clone this repo inside flauk"),
    )

    repositories {
        google()
        mavenCentral()
        gradlePluginPortal()
    }
}

plugins {
    id("dev.flutter.flutter-plugin-loader") version "1.0.0"
    id("flauk.android")
}

include(":app")
// Feature modules link against the base's universal output, which --split-per-abi APKs don't have.
if (startParameter.projectProperties["deferred-components"] == "true") {
    include(":mpe")
    if (startParameter.projectProperties["npu"] == "1") include(":mpe_npu_qualcomm")
}
