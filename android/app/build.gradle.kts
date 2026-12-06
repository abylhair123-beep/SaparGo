import java.io.FileInputStream
import java.util.Properties

plugins {
    id("com.android.application")
    id("kotlin-android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

val keystorePropertiesFile = rootProject.file("key.properties")
val keystoreProperties = Properties()
if (keystorePropertiesFile.exists()) {
    keystoreProperties.load(FileInputStream(keystorePropertiesFile))
}

android {
    namespace = "kz.sapar.turfirm"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = "28.2.13676358"

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    kotlinOptions {
        jvmTarget = JavaVersion.VERSION_17.toString()
    }

    defaultConfig {
        applicationId = "kz.sapar.turfirm"
        minSdk = 26
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        create("release") {
            val storeFileVal = keystoreProperties.getProperty("storeFile")
            if (storeFileVal != null && file(storeFileVal).exists()) {
                keyAlias = keystoreProperties.getProperty("keyAlias")
                keyPassword = keystoreProperties.getProperty("keyPassword")
                storeFile = file(storeFileVal)
                storePassword = keystoreProperties.getProperty("storePassword")
            }
        }
    }

    buildTypes {
        release {
            signingConfig = signingConfigs.getByName("release")
            // R8: минификация, обфускация и удаление неиспользуемых ресурсов.
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro",
            )
        }
    }
}

// Release нельзя подписывать debug-ключом: без настоящего key.properties и .jks
// сборка release (apk/appbundle) должна падать, а не тихо выпускать debug-подпись.
val isReleaseBuildRequested = gradle.startParameter.taskNames.any {
    it.contains("Release", ignoreCase = true)
}
if (isReleaseBuildRequested) {
    val storeFileVal = keystoreProperties.getProperty("storeFile")
    if (!keystorePropertiesFile.exists()) {
        throw GradleException(
            "android/key.properties не найден. Release-сборка требует ключ подписи " +
                "(см. android/key.properties.example)."
        )
    }
    if (storeFileVal == null || !file(storeFileVal).exists()) {
        throw GradleException(
            "Keystore из key.properties (storeFile=$storeFileVal) не найден в android/app/."
        )
    }
}

flutter {
    source = "../.."
}
