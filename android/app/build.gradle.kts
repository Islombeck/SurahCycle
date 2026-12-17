import java.util.Base64

plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.android")
    id("org.jetbrains.kotlin.plugin.compose")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Flutter passes --dart-define and --dart-define-from-file through this same
// Base64-encoded Gradle property. Derive the native callback from those exact
// values, so a project override cannot leave the browser listening on Cloud's
// old scheme. Never log the definitions: unrelated ones may contain secrets.
val dartDefines = providers.gradleProperty("dart-defines").orNull.orEmpty()
    .split(',')
    .filter { it.isNotEmpty() }
    .associate { encoded ->
        val decoded = try {
            String(Base64.getDecoder().decode(encoded), Charsets.UTF_8)
        } catch (_: IllegalArgumentException) {
            throw GradleException("A Flutter dart-define is not valid Base64.")
        }
        val separator = decoded.indexOf('=')
        if (separator <= 0) {
            throw GradleException("A Flutter dart-define must use NAME=value.")
        }
        decoded.substring(0, separator) to decoded.substring(separator + 1)
    }
val appwriteProjectId = (dartDefines["APPWRITE_PROJECT_ID"]
    ?: "6aa91956000d1d490a3e").trim()
// An explicitly empty project is allowed for a local-only build. A nonempty
// id must satisfy Appwrite's id rule and flutter_web_auth_2's scheme rule.
if (appwriteProjectId.isNotEmpty() &&
    !Regex("^[a-z0-9][a-z0-9.-]{0,35}$").matches(appwriteProjectId)
) {
    throw GradleException("APPWRITE_PROJECT_ID cannot form a mobile OAuth callback scheme.")
}

android {
    namespace = "dev.murajaah.murajaah"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    buildFeatures {
        compose = true
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "dev.murajaah.murajaah"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        manifestPlaceholders["appwriteCallbackScheme"] = "appwrite-callback-$appwriteProjectId"
    }

    buildTypes {
        release {
            // TODO: Add your own signing config for the release build.
            // Signing with the debug keys for now, so `flutter run --release` works.
            signingConfig = signingConfigs.getByName("debug")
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

dependencies {
    // Glance 1.1.1 is the current stable line compatible with compileSdk 36.
    implementation("androidx.glance:glance-appwidget:1.1.1")

    // Plain JVM tests for the widget's pure arithmetic — which window a
    // clock reading falls in, what a countdown counts to. Nothing Android.
    testImplementation("junit:junit:4.13.2")
}
