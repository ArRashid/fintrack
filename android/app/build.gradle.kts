plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "io.github.arrashid.ledger"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "io.github.arrashid.ledger"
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
    }

    buildTypes {
        // Release shrinks (R8) and is signed from LEDGER_* environment
        // variables (CI decodes the keystore from a secret); unsigned when
        // unset, so never ship a debug-signed release by accident.
        getByName("release") {
            isMinifyEnabled = true
            if (System.getenv("LEDGER_KEYSTORE_FILE") != null) {
                signingConfig = signingConfigs.create("ledger") {
                    storeFile = File(System.getenv("LEDGER_KEYSTORE_FILE"))
                    storePassword = System.getenv("LEDGER_KEYSTORE_PASSWORD")
                    keyAlias = System.getenv("LEDGER_KEY_ALIAS")
                    keyPassword = System.getenv("LEDGER_KEY_PASSWORD")
                }
            }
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
