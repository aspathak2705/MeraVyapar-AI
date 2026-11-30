import java.util.Properties
import org.gradle.api.GradleException

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

val keystoreProperties = Properties()
val keystorePropertiesFile = rootProject.file("key.properties")
if (keystorePropertiesFile.exists()) {
    keystorePropertiesFile.inputStream().use { keystoreProperties.load(it) }
}

fun resolveSigningValue(propKey: String, envKey: String): String? {
    val propVal = keystoreProperties.getProperty(propKey)?.trim()
    if (!propVal.isNullOrEmpty()) return propVal
    val envVal = System.getenv(envKey)?.trim()
    return if (!envVal.isNullOrEmpty()) envVal else null
}

val prodApplicationId = resolveSigningValue("applicationId", "ANDROID_APPLICATION_ID")
    ?: "com.example.frontend"

android {
    namespace = "com.example.frontend"
    compileSdk = 37
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // Production Application ID must be supplied via ANDROID_APPLICATION_ID or android/key.properties
        // before public Play Store distribution (com.example.frontend is a non-distributable placeholder).
        applicationId = prodApplicationId
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        create("release") {
            val keystorePath = resolveSigningValue("storeFile", "ANDROID_KEYSTORE_PATH")
            if (keystorePath != null && file(keystorePath).exists()) {
                storeFile = file(keystorePath)
                storePassword = resolveSigningValue("storePassword", "ANDROID_KEYSTORE_PASSWORD")
                keyAlias = resolveSigningValue("keyAlias", "ANDROID_KEY_ALIAS")
                keyPassword = resolveSigningValue("keyPassword", "ANDROID_KEY_PASSWORD")
            }
        }
    }

    buildTypes {
        release {
            val releaseSigning = signingConfigs.getByName("release")
            val isReleaseTask = gradle.startParameter.taskNames.any {
                it.contains("release", ignoreCase = true)
            }
            if (isReleaseTask) {
                if (prodApplicationId == "com.example.frontend") {
                    throw GradleException(
                        "Release build blocked: placeholder applicationId 'com.example.frontend' is active. " +
                            "Set ANDROID_APPLICATION_ID or applicationId in android/key.properties."
                    )
                }
                if (releaseSigning.storeFile == null ||
                    !releaseSigning.storeFile!!.exists() ||
                    releaseSigning.storePassword.isNullOrEmpty() ||
                    releaseSigning.keyAlias.isNullOrEmpty() ||
                    releaseSigning.keyPassword.isNullOrEmpty()
                ) {
                    throw GradleException(
                        "Release build blocked: production release signing is not configured. " +
                            "Provide android/key.properties or ANDROID_KEYSTORE_PATH, ANDROID_KEYSTORE_PASSWORD, " +
                            "ANDROID_KEY_ALIAS, and ANDROID_KEY_PASSWORD. Debug keystore fallback is disabled."
                    )
                }
            }
            signingConfig = releaseSigning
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
