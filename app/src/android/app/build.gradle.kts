import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// A separate CI job signs the direct Android APK. The build job has no key.
val externalSigning = providers.environmentVariable("DVIZZH_EXTERNAL_SIGNING")
    .orElse("false").get().toBooleanStrict()
val signingDir = file(
    providers.environmentVariable("DVIZZH_SIGNING_DIR")
        .orElse("${System.getProperty("user.home")}/.android/dvizzh").get(),
)
val releaseKey = signingDir.resolve("release.p12")
val releaseProperties = signingDir.resolve("release.properties")
val releasePassword = Properties().apply {
    if (!externalSigning && releaseProperties.isFile) releaseProperties.inputStream().use { load(it) }
}.getProperty("storePassword")

android {
    buildFeatures { buildConfig = true }
    flavorDimensions += "distribution"
    productFlavors {
        create("direct") { dimension = "distribution" }
        create("googlePlay") { dimension = "distribution" }
        create("ruStore") { dimension = "distribution" }
    }
    signingConfigs {
        create("release") {
            storeType = "PKCS12"
            storeFile = releaseKey
            storePassword = releasePassword
            keyAlias = "dvizzh"
            keyPassword = releasePassword
        }
    }

    namespace = "app.dvizzh.dvizzh_app"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "app.dvizzh.dvizzh_app"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = maxOf(flutter.minSdkVersion, 26) // MapKit Lite requires Android 8.0.
        targetSdk = flutter.targetSdkVersion
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    buildTypes {
        release {
            signingConfig = if (externalSigning) null else signingConfigs.getByName("release")
        }
    }
}

if (externalSigning) {
    // Store variants must never inherit unsigned release settings.
    androidComponents.beforeVariants(androidComponents.selector().withBuildType("release")) {
        if (it.flavorName != "direct") it.enable = false
    }
} else {
    val verifySigningKey by tasks.registering {
        val configured = releaseKey.isFile && !releasePassword.isNullOrBlank()
        doLast {
            check(configured) {
                "Missing release.p12 or release.properties. Configure DVIZZH_SIGNING_DIR."
            }
        }
    }
    tasks.matching { it.name.startsWith("pre") && it.name.endsWith("ReleaseBuild") }
        .configureEach { dependsOn(verifySigningKey) }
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
    implementation("androidx.core:core:1.17.0")
    implementation("com.google.android.gms:play-services-location:21.1.0")
}
