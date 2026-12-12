plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Signing, Java 17 and plugin versions come from flauk (android/build-logic).
android {
    namespace = "com.aukmind.sonivella"
    compileSdk = 37
    ndkVersion = flutter.ndkVersion

    defaultConfig {
        applicationId = "com.aukmind.sonivella"
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }
}

flutter {
    source = "../.."
}

// A Flutter build without deferred components deletes this file it does not produce; put it back.
val loadingUnits = rootProject.file("../deferred_components_loading_units.yaml")
val loadingUnitsCopy = layout.buildDirectory.file("deferred_components_loading_units.yaml")
tasks.matching { it.name.startsWith("compileFlutterBuild") }.configureEach {
    doFirst { if (loadingUnits.isFile) loadingUnits.copyTo(loadingUnitsCopy.get().asFile, overwrite = true) }
    doLast {
        val copy = loadingUnitsCopy.get().asFile
        if (!loadingUnits.isFile && copy.isFile) copy.copyTo(loadingUnits)
    }
}

// Libraries the optional NPU module brings, for the deferred component manager to load once it is in: all but
// the Hexagon skeletons (DSP code), the delegate last.
// QNN only goes in with -Pnpu=1 (flauk's NPU=1).
val npu = project.findProperty("npu")?.toString() == "1"
val qnnLibs = rootProject.file("../../packages/audio_io/third_party/litert-qnn/arm64-v8a")
    .listFiles { f -> npu && f.name.endsWith(".so") && !f.name.contains("Skel") }.orEmpty()
    .map { it.name.removePrefix("lib").removeSuffix(".so") }
    .sortedBy { it == "QnnTFLiteDelegate" }
if (!npu) android.dynamicFeatures.remove(":mpe_npu_qualcomm")
android.buildFeatures.buildConfig = true
android.defaultConfig.buildConfigField("String", "QNN_LIBS", "\"${qnnLibs.joinToString(",")}\"")

// An APK has no modules to download, so LiteRT goes in the base like the model's assets, and QNN too when the
// build fetched it (tool/fetch_litert.sh --qnn), extracted because the DSP loads its skeletons from files.
if (project.findProperty("deferred-components")?.toString() != "true") {
    // Flutter registers them on every build; settings.gradle.kts only includes them for bundles.
    android.dynamicFeatures.clear()
    val main = android.sourceSets.getByName("main")
    main.jniLibs.srcDir(rootProject.file("../../packages/audio_io/third_party/litert"))
    if (qnnLibs.isNotEmpty()) {
        main.jniLibs.srcDir(rootProject.file("../../packages/audio_io/third_party/litert-qnn"))
        android.packaging.jniLibs.useLegacyPackaging = true
    }
}

dependencies {
    // The engine's deferred component manager needs play:core 1.x, which Play rejects; ours uses this.
    implementation("com.google.android.play:feature-delivery:2.1.0")
}
