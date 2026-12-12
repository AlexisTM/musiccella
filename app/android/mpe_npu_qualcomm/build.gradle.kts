import com.android.build.api.dsl.ApplicationExtension

plugins {
    id("com.android.dynamic-feature")
}

val app = project(":app").extensions.getByType(ApplicationExtension::class.java)

android {
    namespace = "com.aukmind.musiccella.mpe_npu_qualcomm"
    compileSdk = app.compileSdk

    defaultConfig {
        minSdk = app.defaultConfig.minSdk
    }

    // Compressed and extracted on install: the Hexagon DSP loads its skeleton libraries from files.
    packaging {
        jniLibs.useLegacyPackaging = true
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    // flutter build appbundle writes the component's assets and Dart code here.
    sourceSets {
        for (mode in listOf("debug", "release")) {
            getByName(mode) {
                assets.srcDir(layout.buildDirectory.dir("intermediates/flutter/$mode/deferred_assets").get().asFile)
                jniLibs.srcDir(layout.buildDirectory.dir("intermediates/flutter/$mode/deferred_libs").get().asFile)
                // packages/audio_io/tool/fetch_litert.sh --qnn fills it.
                // Only bundles split it out; an APK build puts it in the base (app/build.gradle.kts).
                if (project.findProperty("deferred-components")?.toString() == "true") {
                    jniLibs.srcDir(rootProject.file("../../packages/audio_io/third_party/litert-qnn"))
                }
            }
        }
    }
}

// The app's Flutter build writes those directories.
tasks.configureEach {
    for (mode in listOf("Debug", "Release")) {
        if (name == "merge${mode}Assets" || name == "merge${mode}JniLibFolders") {
            dependsOn(":app:compileFlutterBuild$mode")
        }
    }
}

dependencies {
    implementation(project(":app"))
}
