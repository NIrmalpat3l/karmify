plugins {
    id("com.android.application")
    id("kotlin-android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "app.karmify.karmify"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_11
        targetCompatibility = JavaVersion.VERSION_11
    }

    kotlinOptions {
        jvmTarget = JavaVersion.VERSION_11.toString()
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "app.karmify.karmify"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        // Android 8: what the phone's AI model needs.
        minSdk = maxOf(26, flutter.minSdkVersion)
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    buildTypes {
        release {
            // TODO: Add your own signing config for the release build.
            // Signing with the debug keys for now, so `flutter run --release` works.
            signingConfig = signingConfigs.getByName("debug")
        }
    }
}

flutter {
    source = "../.."
}

dependencies {
    // Google's QR scanner UI from Play services: no camera permission needed.
    implementation("com.google.android.gms:play-services-code-scanner:16.1.0")
    // ModuleInstall API, to fetch the scanner module on demand.
    implementation("com.google.android.gms:play-services-base:18.5.0")
    // Reads shared receipts on the phone. The model ships inside the app, so it
    // works offline and right after install.
    implementation("com.google.mlkit:text-recognition:16.0.1")
    // Draws the QR handed to a UPI app, and shares it safely.
    implementation("com.google.zxing:core:3.5.3")
    implementation("androidx.core:core:1.13.1")
    // Gemini Nano, the AI model on newer phones. Suggests who a payment was for
    // without sending it anywhere.
    implementation("com.google.mlkit:genai-prompt:1.0.0")
    implementation("org.jetbrains.kotlinx:kotlinx-coroutines-android:1.10.2")
    testImplementation("junit:junit:4.13.2")
}
