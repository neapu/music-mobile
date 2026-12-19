import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

val keystoreProps = Properties().apply {
    val file = rootProject.file("../keystore.properties")
    if (file.isFile) {
        file.inputStream().use { load(it) }
    } else {
        val androidLocalFile = rootProject.file("keystore.properties")
        if (androidLocalFile.isFile) {
            androidLocalFile.inputStream().use { load(it) }
        }
    }
}

fun signingProp(propKey: String, envKey: String): String? {
    return keystoreProps.getProperty(propKey)?.takeIf { it.isNotBlank() }
        ?: System.getenv(envKey)?.takeIf { it.isNotBlank() }
}

val defaultReleaseKeystore = file("${System.getProperty("user.home")}/android/neapu-android-release-key.jks")
val releaseStorePath = signingProp("storeFile", "NEAPU_KEYSTORE_PATH")
val releaseStoreFile = when {
    releaseStorePath != null -> {
        val f = file(releaseStorePath)
        if (f.isAbsolute) f else rootProject.file("../$releaseStorePath")
    }
    defaultReleaseKeystore.isFile -> defaultReleaseKeystore
    else -> null
}
val releaseStorePassword = signingProp("storePassword", "NEAPU_KEYSTORE_PASSWORD")
val releaseKeyAlias = signingProp("keyAlias", "NEAPU_KEY_ALIAS")
val releaseKeyPassword = signingProp("keyPassword", "NEAPU_KEY_PASSWORD")
val hasReleaseKeystore = releaseStoreFile?.isFile == true &&
    !releaseStorePassword.isNullOrBlank() &&
    !releaseKeyAlias.isNullOrBlank() &&
    !releaseKeyPassword.isNullOrBlank()

android {
    namespace = "com.neapu.music"
    compileSdk = maxOf(flutter.compileSdkVersion, 37)
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "com.neapu.music"
        minSdk = maxOf(flutter.minSdkVersion, 26)
        targetSdk = maxOf(flutter.targetSdkVersion, 37)
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        if (hasReleaseKeystore) {
            create("release") {
                storeFile = releaseStoreFile
                storePassword = releaseStorePassword
                keyAlias = releaseKeyAlias
                keyPassword = releaseKeyPassword
            }
        }
    }

    buildTypes {
        release {
            signingConfig = if (hasReleaseKeystore) {
                signingConfigs.getByName("release")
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
