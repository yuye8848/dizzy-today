import java.io.FileInputStream
import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Build24: dedicated project signing key. CI writes
// android/key.properties (gitignored) pointing at the keystore
// restored from the DEBUG_KEYSTORE_B64 repository secret, so every
// CI build carries the SAME certificate - a runner-generated debug
// key changes on every fresh VM and would make each new build
// uninstallable over the previous one. Local builds without
// key.properties keep the default debug signing, unchanged.
val keystoreProperties = Properties()
val keystorePropertiesFile = rootProject.file("key.properties")
if (keystorePropertiesFile.exists()) {
    keystoreProperties.load(FileInputStream(keystorePropertiesFile))
}
val hasCiKey = keystorePropertiesFile.exists()

android {
    namespace = "com.dizzytoday.dizzy_today"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    signingConfigs {
        if (hasCiKey) {
            create("ci") {
                keyAlias = keystoreProperties["keyAlias"] as String
                keyPassword = keystoreProperties["keyPassword"] as String
                storeFile = file(keystoreProperties["storeFile"] as String)
                storePassword = keystoreProperties["storePassword"] as String
            }
        }
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.dizzytoday.dizzy_today"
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
        debug {
            if (hasCiKey) {
                signingConfig = signingConfigs.getByName("ci")
            }
        }
        release {
            // Signing with the debug-class key for now, so
            // `flutter run --release` works: the dedicated CI key
            // when key.properties is present, else the local debug
            // key, exactly as before build24.
            signingConfig = if (hasCiKey) {
                signingConfigs.getByName("ci")
            } else {
                signingConfigs.getByName("debug")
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

dependencies {
    // Build32 (item A): the hand-rolled CameraX capture session
    // (CxSession.kt) - Preview + VideoCapture + ImageAnalysis in
    // ONE camera session, so analysis frames keep flowing while
    // the video records. Declared on the app module itself: the
    // camera plugin's own CameraX dependencies are its
    // implementation detail and are not on this module's
    // compile classpath.
    implementation("androidx.camera:camera-core:1.4.1")
    implementation("androidx.camera:camera-camera2:1.4.1")
    implementation("androidx.camera:camera-lifecycle:1.4.1")
    implementation("androidx.camera:camera-video:1.4.1")
    implementation("androidx.camera:camera-view:1.4.1")
    implementation("com.google.guava:listenablefuture:1.0")
}
