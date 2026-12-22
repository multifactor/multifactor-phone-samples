plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.android")
    id("org.jetbrains.kotlin.plugin.compose")
}

val sampleServerHost = providers.gradleProperty("sampleServerHost").get()

android {
    namespace = "com.multifactor.samples.phone"
    compileSdk = 36

    defaultConfig {
        applicationId = "com.multifactor.samples.phone"
        minSdk = 26
        targetSdk = 36
        versionCode = 1
        versionName = "1.0"
        buildConfigField("String", "SAMPLE_SERVER_HOST", "\"$sampleServerHost\"")
        manifestPlaceholders["sampleServerHost"] = sampleServerHost
    }

    signingConfigs {
        // The sample's own debug key, kept beside it (a debug key is no
        // secret), so the server's assetlinks.json can list its fingerprint.
        getByName("debug") {
            storeFile = file("../debug.keystore")
            storePassword = "android"
            keyAlias = "androiddebugkey"
            keyPassword = "android"
        }
    }

    buildFeatures {
        compose = true
        buildConfig = true
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
}

kotlin {
    jvmToolchain(17)
}

dependencies {
    // Chrome's Auth Tab (Chrome 137 and later), and the Custom Tab it falls back to.
    implementation("androidx.browser:browser:1.10.0")
    implementation("androidx.activity:activity-compose:1.10.1")
    implementation("androidx.lifecycle:lifecycle-runtime-ktx:2.9.4")
    implementation(platform("androidx.compose:compose-bom:2025.12.01"))
    implementation("androidx.compose.material3:material3")
    implementation("androidx.compose.ui:ui")
    implementation("org.jetbrains.kotlinx:kotlinx-coroutines-android:1.10.2")

    testImplementation("junit:junit:4.13.2")
    // The real org.json for the JVM tests (Android's own is only on a phone).
    testImplementation("org.json:json:20250517")
}
