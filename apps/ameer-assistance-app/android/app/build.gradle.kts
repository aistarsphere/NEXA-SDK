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
// NEXA_DEBUG_SIGN=1 forces the debug key onto a release build, also on a
// machine that has the release key: the result can never be a store-signed
// package. It is the only way to build a local or internal QA release.
val debugSignRelease = System.getenv("NEXA_DEBUG_SIGN") == "1"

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
val devToolsOn = dartDefinesTurnDevToolsOn(project.findProperty("dart-defines")?.toString())

// What Gradle was asked to produce for this app.
enum class BuildKind { DEBUG, RELEASE_APK, RELEASE_BUNDLE }

fun buildKindOf(tasks: Collection<String>): BuildKind = when {
    tasks.any { Regex("bundle.*Release").matches(it) } -> BuildKind.RELEASE_BUNDLE
    tasks.any { Regex("(assemble|package).*Release").matches(it) } -> BuildKind.RELEASE_APK
    else -> BuildKind.DEBUG // debug and profile: always debug-signed
}

// signing: "release", "debug" or null (none); qa: the internal QA build
// (developer tools, debug-signed); problem: why the build must stop, or null.
data class BuildVerdict(val signing: String?, val qa: Boolean, val problem: String?)

// The one place that decides signing and what is refused (AUTH-12).
//
//  * Store release: release key, no developer tools; APK or app bundle.
//  * Internal QA release: NEXA_DEBUG_SIGN=1 (debug key, even when the release
//    key exists) + NEXA_DEV_TOOLS=true, APK only; versionName gets "-qa".
//  * Local release without developer tools: NEXA_DEBUG_SIGN=1.
//  * Refused: developer tools in an app bundle (store format) or in a
//    package signed with the release key; a release with no signing choice.
fun buildVerdict(
    hasKey: Boolean,
    debugSign: Boolean,
    devTools: Boolean,
    kind: BuildKind,
): BuildVerdict {
    if (kind == BuildKind.DEBUG) return BuildVerdict("debug", false, null)
    val signing = when {
        debugSign -> "debug" // the explicit opt-in beats the release key
        hasKey -> "release"
        else -> null
    }
    val qaCommand = "Internal QA build (debug-signed APK, never distributed): " +
        "tool/build_qa_apk.sh <defines.json>, which runs NEXA_DEBUG_SIGN=1 flutter build apk " +
        "--release --dart-define-from-file=<defines.json> --dart-define=NEXA_DEV_TOOLS=true."
    val storeCommand = "Store build (needs android/key.properties, see docs/mobile/RELEASE.md): " +
        "flutter build appbundle --release --dart-define-from-file=<release defines.json> " +
        "without NEXA_DEV_TOOLS and without NEXA_DEBUG_SIGN."
    val problem = when {
        devTools && kind == BuildKind.RELEASE_BUNDLE ->
            "NEXA_DEV_TOOLS=true is for internal QA builds only and must not be in an app " +
                "bundle (the store format). Remove the define (also from any " +
                "--dart-define-from-file). $storeCommand $qaCommand"
        devTools && signing == "release" ->
            "NEXA_DEV_TOOLS=true is for internal QA builds only and must not be in a build " +
                "signed with the release key. For a QA build add NEXA_DEBUG_SIGN=1 (it forces " +
                "the debug key even though android/key.properties exists). $qaCommand " +
                "For a store build remove the define. $storeCommand"
        signing == null ->
            "Release signing is not configured. " +
                (if (devTools) "$qaCommand " else "") +
                "$storeCommand Local release without developer tools, not for distribution: " +
                "NEXA_DEBUG_SIGN=1 flutter build apk --release (or flutter run --release)."
        else -> null
    }
    return BuildVerdict(
        signing = signing,
        qa = problem == null && devTools && signing == "debug",
        problem = problem,
    )
}

// Signing and the QA mark are fixed at configuration time; they are the same
// for an APK and a bundle, so the APK row is used.
val releaseVerdict =
    buildVerdict(hasReleaseKey, debugSignRelease, devToolsOn, BuildKind.RELEASE_APK)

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
            signingConfig = when (releaseVerdict.signing) {
                "release" -> signingConfigs.getByName("release")
                "debug" -> signingConfigs.getByName("debug")
                else -> null // refused below: no silent debug-signed release
            }
            // An internal QA build says so in its version ("1.1.0-qa"). It keeps
            // the application id (Google sign-in and Firebase are tied to it);
            // its debug signature already stops it installing over a store build.
            if (releaseVerdict.qa) versionNameSuffix = "-qa"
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

// Stop before any work when the requested build is refused (see buildVerdict).
gradle.taskGraph.whenReady {
    buildVerdict(
        hasKey = hasReleaseKey,
        debugSign = debugSignRelease,
        devTools = devToolsOn,
        kind = buildKindOf(allTasks.filter { it.project == project }.map { it.name }),
    ).problem?.let { throw GradleException(it) }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}
