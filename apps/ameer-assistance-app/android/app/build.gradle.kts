import java.util.Base64
import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Release signing comes from android/key.properties (never committed; see
// docs/mobile/RELEASE.md): storeFile, storePassword, keyAlias, keyPassword.
val keystoreProperties = Properties().apply {
    val f = rootProject.file("key.properties")
    if (f.exists()) f.inputStream().use { load(it) }
}
val hasReleaseKey = keystoreProperties.getProperty("storeFile") != null
// A local, NON-DISTRIBUTABLE release (e.g. `flutter run --release` on a test
// phone) may be debug-signed only by saying so: NEXA_DEBUG_SIGN=1.
val debugSignRelease = System.getenv("NEXA_DEBUG_SIGN") == "1"

android {
    namespace = "com.nexa.nexa_example"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.starsphere.ameer"
        // QA only: NEXA_APP_ID_SUFFIX=.qa installs a second, separate app
        // (own data) next to the real one, for destructive tests.
        System.getenv("NEXA_APP_ID_SUFFIX")?.takeIf { it.isNotBlank() }?.let {
            applicationIdSuffix = it
        }
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        if (hasReleaseKey) {
            create("release") {
                keyAlias = keystoreProperties.getProperty("keyAlias")
                keyPassword = keystoreProperties.getProperty("keyPassword")
                storeFile = file(keystoreProperties.getProperty("storeFile"))
                storePassword = keystoreProperties.getProperty("storePassword")
            }
        }
    }

    buildTypes {
        release {
            signingConfig = when {
                hasReleaseKey -> signingConfigs.getByName("release")
                debugSignRelease -> signingConfigs.getByName("debug")
                else -> null // refused below: no silent debug-signed release
            }
            // Shrink code and resources; keep rules are in proguard-rules.pro.
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro",
            )
        }
    }
}

// A release must be signed with the release key. Without it the build stops
// instead of producing a debug-signed or unsigned package.
gradle.taskGraph.whenReady {
    val buildsRelease = allTasks.any {
        it.project == project &&
            it.name in setOf("assembleRelease", "bundleRelease", "packageRelease")
    }
    if (buildsRelease && !hasReleaseKey && !debugSignRelease) {
        throw GradleException(
            "Release signing is not configured. Create android/key.properties " +
                "(storeFile, storePassword, keyAlias, keyPassword; see " +
                "docs/mobile/RELEASE.md), or set NEXA_DEBUG_SIGN=1 for a local " +
                "build that must NOT be distributed.",
        )
    }
}

// AUTH-12: a store build must never carry the developer tools.
//
// Flutter hands `--dart-define` / `--dart-define-from-file` values to Gradle
// as the property `dart-defines`: comma-separated entries, each the base64
// of `KEY=value`. `bool.fromEnvironment` is true for exactly `true`.
fun dartDefinesTurnDevToolsOn(encoded: String?): Boolean =
    encoded.orEmpty().split(",").any { entry ->
        val define = try {
            String(Base64.getDecoder().decode(entry.trim()), Charsets.UTF_8)
        } catch (e: IllegalArgumentException) {
            ""
        }
        define == "NEXA_DEV_TOOLS=true"
    }

// Why this build must stop, or null. An app bundle only ever goes to a
// store, and a package signed with the release key can be distributed; the
// internal QA build is the debug-signed APK (NEXA_DEBUG_SIGN=1, no
// android/key.properties), which stays allowed.
fun devToolsStoreBuildProblem(
    devTools: Boolean,
    releaseKey: Boolean,
    tasks: Collection<String>,
): String? {
    if (!devTools) return null
    val bundle = "bundleRelease" in tasks
    val releaseSigned = releaseKey &&
        tasks.any { it in setOf("assembleRelease", "bundleRelease", "packageRelease") }
    if (!bundle && !releaseSigned) return null
    return "NEXA_DEV_TOOLS=true is for internal QA builds only and must not be in " +
        (if (bundle) "an app bundle" else "a build signed with the release key") +
        ". Remove the define (also from any --dart-define-from-file). For an " +
        "internal QA build use a debug-signed APK: NEXA_DEBUG_SIGN=1 without " +
        "android/key.properties (never distributed)."
}

gradle.taskGraph.whenReady {
    devToolsStoreBuildProblem(
        devTools = dartDefinesTurnDevToolsOn(project.findProperty("dart-defines")?.toString()),
        releaseKey = hasReleaseKey,
        tasks = allTasks.filter { it.project == project }.map { it.name },
    )?.let { throw GradleException(it) }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}
