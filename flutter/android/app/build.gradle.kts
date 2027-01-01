import com.android.build.api.variant.FilterConfiguration
import java.io.FileInputStream
import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

val keystoreProperties = Properties()
val keystorePropertiesFile = listOf(
    rootProject.file("key.properties"),
    rootProject.file("../../.keystore.properties"),
).firstOrNull { it.isFile }
val hasReleaseSigning = keystorePropertiesFile != null
if (keystorePropertiesFile != null) {
    FileInputStream(keystorePropertiesFile).use { keystoreProperties.load(it) }
}

android {
    namespace = "dev.igrek.songbook"
    compileSdk = 36
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "igrek.songbook"
        minSdk = flutter.minSdkVersion
        targetSdk = 36
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    flavorDimensions += "distribution"
    productFlavors {
        create("play") {
            dimension = "distribution"
            isDefault = true
        }
        create("foss") {
            dimension = "distribution"
        }
    }

    signingConfigs {
        if (hasReleaseSigning) {
            create("release") {
                keyAlias = keystoreProperties.getProperty("keyAlias")
                keyPassword = keystoreProperties.getProperty("keyPassword")
                val rawStoreFile = keystoreProperties.getProperty("storeFile")
                val candidates = listOf(
                    file(rawStoreFile),
                    rootProject.file("../../$rawStoreFile"),
                )
                storeFile = candidates.firstOrNull { it.isFile } ?: file(rawStoreFile)
                storePassword = keystoreProperties.getProperty("storePassword")
            }
        }
    }

    buildTypes {
        release {
            signingConfig = if (hasReleaseSigning) {
                signingConfigs.getByName("release")
            } else {
                signingConfigs.getByName("debug")
            }
        }
    }

    dependenciesInfo {
        includeInApk = false
        includeInBundle = false
    }

    packaging {
        jniLibs {
            useLegacyPackaging = true
        }
    }
}

val abiCodes = mapOf("armeabi-v7a" to 1, "arm64-v8a" to 2, "x86_64" to 3)
val baseVersionCode = flutter.versionCode
androidComponents {
    onVariants { variant ->
        variant.outputs.forEach { output ->
            val abiName = output.filters
                .find { it.filterType == FilterConfiguration.FilterType.ABI }
                ?.identifier
            val abiVersionCode = abiCodes[abiName]
            if (abiVersionCode != null) {
                output.versionCode.set(baseVersionCode * 10 + abiVersionCode)
            }
        }
    }
}

// Keep the bundled offline song catalog out of FOSS/F-Droid APKs while
// keeping it available for Play, Web, and Linux builds.
tasks.matching {
    it.name.startsWith("copyFlutterAssetsFoss")
}.configureEach {
    doLast {
        outputs.files.forEach { dir ->
            val seedFile = file("$dir/flutter_assets/assets/seed/catalog.json.gz")
            if (seedFile.exists()) {
                seedFile.delete()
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
    "playImplementation"("com.google.android.play:review-ktx:2.0.2")
}
