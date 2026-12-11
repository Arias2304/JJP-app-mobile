import java.util.Properties

plugins {
    id("com.android.application")
    // START: FlutterFire Configuration
    id("com.google.gms.google-services")
    // END: FlutterFire Configuration
    // Uploads R8 mapping files so native Android stack traces are readable.
    id("com.google.firebase.crashlytics")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

val qaSigningProperties = Properties()
val qaSigningPropertiesFile = rootProject.file("qa-signing.properties")
if (qaSigningPropertiesFile.isFile) {
    qaSigningPropertiesFile.inputStream().use(qaSigningProperties::load)
}

fun qaSigningValue(name: String): String? =
    qaSigningProperties.getProperty(
        when (name) {
            "STORE_FILE" -> "storeFile"
            "STORE_PASSWORD" -> "storePassword"
            "KEY_ALIAS" -> "keyAlias"
            "KEY_PASSWORD" -> "keyPassword"
            else -> name
        },
    )
        ?: providers.gradleProperty("QA_$name").orNull
        ?: providers.environmentVariable("QA_$name").orNull

val qaStoreFile = qaSigningValue("STORE_FILE")
val qaStorePassword = qaSigningValue("STORE_PASSWORD")
val qaKeyAlias = qaSigningValue("KEY_ALIAS")
val qaKeyPassword = qaSigningValue("KEY_PASSWORD")
val missingQaSigningValues = listOf(
    "QA_STORE_FILE" to qaStoreFile,
    "QA_STORE_PASSWORD" to qaStorePassword,
    "QA_KEY_ALIAS" to qaKeyAlias,
    "QA_KEY_PASSWORD" to qaKeyPassword,
).filter { it.second.isNullOrBlank() }.map { it.first }

android {
    namespace = "co.jjpingenieria.app"
    compileSdk = flutter.compileSdkVersion
    // Android Studio installed this NDK revision. Keeping it explicit prevents
    // Gradle from trying to provision Flutter's older default revision.
    ndkVersion = "30.0.16248370"

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "co.jjpingenieria.app"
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

    signingConfigs {
        create("qaRelease") {
            if (missingQaSigningValues.isEmpty()) {
                storeFile = rootProject.file(qaStoreFile!!)
                storePassword = qaStorePassword
                keyAlias = qaKeyAlias
                keyPassword = qaKeyPassword
            }
        }
    }

    buildTypes {
        release {
            // QA releases never fall back to Android's public debug key.
            signingConfig = signingConfigs.getByName("qaRelease")
            // Sin R8: con la optimización activa, el componente nativo de
            // Crashlytics no se registraba y Firebase no arrancaba
            // ("FirebaseCrashlytics component is not present"). Las builds
            // debug (sin R8) funcionaban. Reactivar solo probando en un
            // celular real con reglas de ProGuard para Firebase.
            isMinifyEnabled = false
            isShrinkResources = false
        }
    }
}

// Fail before packaging a release if the key is absent, while still allowing
// debug builds and IDE sync without signing secrets.
tasks.configureEach {
    if (name == "validateSigningRelease") {
        doFirst {
            check(missingQaSigningValues.isEmpty()) {
                "Missing Android QA signing configuration: " +
                    missingQaSigningValues.joinToString() + ". " +
                    "Set environment variables or android/qa-signing.properties; " +
                    "see docs/android-qa.md."
            }
            check(qaStoreFile != null && rootProject.file(qaStoreFile).isFile) {
                "Android QA keystore not found at '$qaStoreFile'."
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
