import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// The release key lives outside the repository. Without it, release builds are
// signed with the debug key: fine for trying the app, but they cannot update an
// official release.
val releaseKey = Properties().apply {
    val file = rootProject.file("key.properties")
    if (file.exists()) file.inputStream().use { load(it) }
}

android {
    namespace = "com.shahriar.localscan"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "com.shahriar.localscan"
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
        if (!releaseKey.isEmpty) {
            create("release") {
                storeFile = file(releaseKey.getProperty("storeFile"))
                storePassword = releaseKey.getProperty("password")
                keyAlias = releaseKey.getProperty("alias")
                keyPassword = releaseKey.getProperty("password")
            }
        }
    }

    buildTypes {
        release {
            signingConfig =
                signingConfigs.findByName("release") ?: signingConfigs.getByName("debug")
        }
    }
}

// Releases are built for 64-bit and 32-bit ARM. Many low-cost phones run 32-bit
// Android even on a 64-bit processor. Some plugins also add libraries for x86,
// which would let the app install on devices where it cannot start. The same
// goes for the one left out of a smaller APK, made with --target-platform.
val targetPlatforms = (findProperty("target-platform") as String?)?.split(",")
val unusedLibraries = listOf("lib/x86/**", "lib/x86_64/**") +
    mapOf("android-arm" to "lib/armeabi-v7a/**", "android-arm64" to "lib/arm64-v8a/**")
        .filterKeys { targetPlatforms != null && it !in targetPlatforms }.values

androidComponents {
    onVariants(selector().withBuildType("release")) { variant ->
        variant.packaging.jniLibs.excludes.addAll(unusedLibraries)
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
