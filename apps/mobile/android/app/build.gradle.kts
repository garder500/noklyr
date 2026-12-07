import java.io.File
import java.net.URI
import java.security.MessageDigest
import java.util.Properties

val keystoreProperties = Properties().apply {
    val propsFile = rootProject.file("key.properties")
    if (propsFile.isFile) {
        propsFile.inputStream().use(::load)
    }
}

fun signingProp(propKey: String, envKey: String): String =
    (keystoreProperties.getProperty(propKey) ?: System.getenv(envKey))
        ?.trim()
        .orEmpty()

val releaseStorePath = signingProp("storeFile", "CM_KEYSTORE_PATH")
val releaseStorePassword = signingProp("storePassword", "CM_KEYSTORE_PASSWORD")
val releaseKeyAlias = signingProp("keyAlias", "CM_KEY_ALIAS")
val releaseKeyPassword = signingProp("keyPassword", "CM_KEY_PASSWORD")
val releaseStoreFile: File? = releaseStorePath
    .takeIf { it.isNotEmpty() }
    ?.let { path ->
        val raw = File(path)
        if (raw.isAbsolute) raw else rootProject.file(path)
    }
    ?.takeIf { it.isFile }
val hasReleaseSigning = releaseStoreFile != null &&
    releaseStorePassword.isNotEmpty() &&
    releaseKeyAlias.isNotEmpty() &&
    releaseKeyPassword.isNotEmpty()

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "com.noklyr.noklyr"
    compileSdk = 37
    ndkVersion = flutter.ndkVersion

    compileOptions {
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.noklyr.app"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = 26
        targetSdk = flutter.targetSdkVersion
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        if (hasReleaseSigning) {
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
            // Utilise `key.properties` ou les variables Codemagic (`CM_KEYSTORE_*`),
            // sinon repli automatique sur debug pour les tests locaux sans keystore.
            signingConfig = if (hasReleaseSigning) {
                signingConfigs.getByName("release")
            } else {
                signingConfigs.getByName("debug")
            }
            proguardFiles("proguard-rules.pro")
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
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.5")
    implementation("com.google.mlkit:genai-prompt:1.0.0-beta5")
    implementation("com.google.mlkit:translate:17.0.3")
    implementation("com.google.mlkit:language-id:17.0.6")
    implementation("com.google.mlkit:text-recognition:16.0.1")
    implementation("com.google.mlkit:text-recognition-japanese:16.0.1")
    implementation("com.google.mlkit:text-recognition-chinese:16.0.1")
    implementation("com.google.mlkit:text-recognition-korean:16.0.1")
    implementation("com.google.mlkit:barcode-scanning:17.3.0")
    implementation("com.google.mlkit:entity-extraction:16.0.0-beta6")
    implementation("com.google.mediapipe:tasks-genai:0.10.35")
    implementation("com.google.ai.edge.litertlm:litertlm-android:0.20.1")
    implementation("com.google.zxing:core:3.5.3")
    implementation("org.jetbrains.kotlinx:kotlinx-coroutines-android:1.10.1")
    // Lightweight isolated JS runtime for sandboxed evalJs.
    implementation("androidx.javascriptengine:javascriptengine:1.0.0")
    implementation("androidx.concurrent:concurrent-futures:1.2.0")
    // In-app camera for Translate Pro live OCR (CameraX + ML Kit analyzer).
    implementation("androidx.camera:camera-core:1.6.2")
    implementation("androidx.camera:camera-camera2:1.6.2")
    implementation("androidx.camera:camera-lifecycle:1.6.2")
    implementation("androidx.camera:camera-view:1.6.2")
    implementation("androidx.camera:camera-mlkit-vision:1.6.2")
    // Offline Whisper ASR + spoken language detection (Translate Pro auto voice).
    implementation(files(sherpaOnnxAar))
    // Google Play In-App Updates (flexible/immediate update prompts from Play Store).
    implementation("com.google.android.play:app-update:2.1.0")
    implementation("com.google.android.play:app-update-ktx:2.1.0")
}

// sherpa-onnx is only published as a GitHub release AAR (52 MB): fetched once
// at configuration time into app/libs (git-ignored) and checksum-verified.
val sherpaOnnxAar: File
    get() {
        val version = "2.0.2"
        val sha256 = "6420cfb86c2ef8462dadd77b2202b7430487bdfb2bc715e9ce2864871209a80e"
        val file = file("libs/sherpa-onnx-$version.aar")
        fun digest(f: File) = MessageDigest.getInstance("SHA-256")
            .digest(f.readBytes()).joinToString("") { "%02x".format(it) }
        if (!file.exists() || digest(file) != sha256) {
            file.parentFile.mkdirs()
            val url = "https://github.com/k2-fsa/sherpa-onnx/releases/download/v$version/sherpa-onnx-$version.aar"
            logger.lifecycle("Downloading sherpa-onnx $version AAR...")
            URI(url).toURL().openStream().use { input -> file.outputStream().use { input.copyTo(it) } }
            check(digest(file) == sha256) { "sherpa-onnx AAR checksum mismatch" }
        }
        return file
    }
