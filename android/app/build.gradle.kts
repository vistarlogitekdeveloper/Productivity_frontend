import java.io.FileInputStream
import java.util.Properties

plugins {
    id("com.android.application")
    id("kotlin-android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Release signing (see android/RELEASE_SIGNING.md). android/key.properties and
// the keystore it points at stay on the build machine — both are git-ignored
// (android/.gitignore). Without them the release build falls back to the debug
// key, as before, so a fresh checkout still builds.
val keystorePropertiesFile = rootProject.file("key.properties")
val keystoreProperties = Properties().apply {
    if (keystorePropertiesFile.exists()) load(FileInputStream(keystorePropertiesFile))
}
val hasReleaseKey = keystorePropertiesFile.exists()
logger.lifecycle(
    if (hasReleaseKey) ">> Release build signed with the release key (android/key.properties)"
    else ">> No android/key.properties: release build signed with the DEBUG key (test builds only)"
)

android {
    namespace = "com.example.productivity_tracker"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    kotlinOptions {
        jvmTarget = JavaVersion.VERSION_17.toString()
    }

    defaultConfig {
        // Permanent Play Store id (Play rejects com.example.*). NEVER change it
        // again: Android and Play treat a new id as a different app. Phones with
        // an old com.example.productivity_tracker APK get this as a second app and should
        // uninstall the old one. `namespace` above is only the Kotlin package of
        // MainActivity and can stay as it is.
        applicationId = "com.vistarlogitek.productivity"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        // From pubspec.yaml `version: <name>+<code>`. The code MUST go up for
        // every build handed out or uploaded to Play.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        if (hasReleaseKey) {
            create("release") {
                keyAlias = keystoreProperties.getProperty("keyAlias")
                keyPassword = keystoreProperties.getProperty("keyPassword")
                storeFile = file(keystoreProperties.getProperty("storeFile"))
                storePassword = keystoreProperties.getProperty("storePassword")
            }
        }
    }

    buildTypes {
        release {
            signingConfig = if (hasReleaseKey) {
                signingConfigs.getByName("release")
            } else {
                // No key on this machine: debug-signed, as before. Fine for a
                // test build; Play rejects a debug-signed bundle.
                signingConfigs.getByName("debug")
            }
            // NOTE: no `ndk.abiFilters` here on purpose — it conflicts with
            // `flutter build apk --split-per-abi` (AGP forbids abiFilters +
            // abi splits together). Use `--split-per-abi` (per-ABI APKs) or
            // `--target-platform android-arm64` (single arm64 APK) to slim
            // the build instead.
        }
    }
}

// Point Mobile EmKit SDK. Ships as an .aar under android/app/libs and is
// consumed as a local file dependency — Point Mobile publish no Maven
// coordinate for it.
//
// Rugged Point Mobile handhelds (PM75, RS35 and family) deliver scan results
// ONLY through this SDK's Kotlin/AIDL surface. A plain BroadcastReceiver on
// `device.scanner.RESULT` — the action their public docs name — hears nothing
// at all; see the long note in MainActivity.kt for what actually fires.
//
// The .aar is absent on every other device, and MainActivity catches that, so
// this dependency does not stop the app building or running on a phone.
dependencies {
    implementation(fileTree(mapOf(
        "dir" to "libs",
        "include" to listOf("*.aar"),
    )))
}

flutter {
    source = "../.."
}
