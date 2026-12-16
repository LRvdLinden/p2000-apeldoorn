import java.util.Properties

plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.android")
    id("org.jetbrains.kotlin.plugin.compose")
    id("org.jetbrains.kotlin.plugin.serialization")
}

// Push via Firebase only when google-services.json is present (CI writes it from a secret). Without it the
// app builds and runs, only without push.
val hasFirebase = file("google-services.json").exists()
if (hasFirebase) apply(plugin = "com.google.gms.google-services")

// Version: like the Apple apps; the build number comes from CI (ANDROID_BUILD = run number of the workflow).
// 2.1.1: never lower than 138 (also locally), so a build always installs over 2.1.1 (137) and earlier.
val buildNumber = maxOf((System.getenv("ANDROID_BUILD") ?: "138").toIntOrNull() ?: 138, 138)

// Release signing: keystore.properties locally, or the environment in CI (secrets ANDROID_KEYSTORE_*).
val signing = Properties().apply {
    val f = rootProject.file("keystore.properties")
    if (f.exists()) f.inputStream().use { load(it) }
    System.getenv("ANDROID_KEYSTORE_FILE")?.let { put("storeFile", it) }
    System.getenv("ANDROID_KEYSTORE_PASSWORD")?.let { put("storePassword", it); put("keyPassword", it) }
    System.getenv("ANDROID_KEY_ALIAS")?.let { put("keyAlias", it) }
}

android {
    namespace = "nl.lrvdlinden.aalerts"
    compileSdk = 35

    defaultConfig {
        applicationId = "nl.lrvdlinden.aalerts"
        minSdk = 24
        targetSdk = 35
        versionCode = buildNumber
        versionName = "2.1.1"
        buildConfigField("String", "API_BASE", "\"https://api.a-alerts.nl/\"")
        // The old server: a device signs off there once, so pushes never arrive twice.
        buildConfigField("String", "OLD_API_BASE", "\"https://p2000-apeldoorn-api.lrvdlinden.workers.dev/\"")
        // Key of the API token (CI secret AALERTS_KEY; empty in a local build = no token).
        buildConfigField("String", "API_KEY", "\"${System.getenv("AALERTS_KEY") ?: ""}\"")
        buildConfigField("String", "WEBSITE", "\"https://a-alerts.nl\"")
        buildConfigField("boolean", "HAS_FIREBASE", hasFirebase.toString())
        // Phones only (arm64 + armv7) keeps the APK small; the emulator test sets ANDROID_ALL_ABIS=1.
        if (System.getenv("ANDROID_ALL_ABIS") != "1") ndk { abiFilters += listOf("arm64-v8a", "armeabi-v7a") }
    }

    signingConfigs {
        if (signing.getProperty("storeFile") != null) {
            create("release") {
                storeFile = file(signing.getProperty("storeFile"))
                storePassword = signing.getProperty("storePassword")
                keyAlias = signing.getProperty("keyAlias") ?: "a-alerts"
                keyPassword = signing.getProperty("keyPassword") ?: signing.getProperty("storePassword")
            }
        }
    }

    buildTypes {
        release {
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"), "proguard-rules.pro")
            signingConfig = signingConfigs.findByName("release") ?: signingConfigs.getByName("debug")
        }
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
    kotlinOptions { jvmTarget = "17" }
    buildFeatures {
        compose = true
        buildConfig = true
    }
    testOptions { unitTests.isReturnDefaultValues = true }
    packaging {
        resources.excludes += "/META-INF/{AL2.0,LGPL2.1}"
    }
}

dependencies {
    val composeBom = platform("androidx.compose:compose-bom:2024.12.01")
    implementation(composeBom)
    implementation("androidx.core:core-ktx:1.15.0")
    implementation("androidx.activity:activity-compose:1.9.3")
    implementation("androidx.fragment:fragment-ktx:1.8.5")
    implementation("androidx.lifecycle:lifecycle-runtime-compose:2.8.7")
    implementation("androidx.lifecycle:lifecycle-viewmodel-compose:2.8.7")
    implementation("androidx.lifecycle:lifecycle-process:2.8.7")
    implementation("androidx.navigation:navigation-compose:2.8.5")
    implementation("androidx.compose.ui:ui")
    implementation("androidx.compose.material3:material3")
    implementation("androidx.compose.material:material-icons-extended")
    implementation("androidx.compose.ui:ui-tooling-preview")
    implementation("androidx.core:core-splashscreen:1.0.1")
    implementation("androidx.biometric:biometric:1.1.0")
    implementation("androidx.work:work-runtime-ktx:2.10.0")
    implementation("androidx.glance:glance-appwidget:1.1.1")
    implementation("androidx.glance:glance-material3:1.1.1")
    implementation("org.jetbrains.kotlinx:kotlinx-serialization-json:1.7.3")
    implementation("org.jetbrains.kotlinx:kotlinx-coroutines-android:1.9.0")
    implementation("org.jetbrains.kotlinx:kotlinx-coroutines-play-services:1.9.0")
    implementation("com.squareup.okhttp3:okhttp:4.12.0")
    implementation("org.maplibre.gl:android-sdk:11.8.0")
    implementation(platform("com.google.firebase:firebase-bom:33.7.0"))
    implementation("com.google.firebase:firebase-messaging")
    debugImplementation("androidx.compose.ui:ui-tooling")
    // 2.1.1: unit test of the statistics parsers with real API answers (src/test/resources/probe).
    testImplementation("junit:junit:4.13.2")
}
