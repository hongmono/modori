import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

if (file("google-services.json").exists()) {
    apply(plugin = "com.google.gms.google-services")
}

// The release key: CI passes it through MODORI_* environment variables; on the Mac it lives in
// ~/.config/modori-app/key.properties (see README). Without either, release builds refuse to sign.
val releaseKey: Map<String, String>? = run {
    val env = System.getenv()
    if (env["MODORI_UNSIGNED"] == "1") {
        // Public builds never read the key. A separate release step signs the result.
        null
    } else if (env["MODORI_KEYSTORE"] != null) {
        mapOf("storeFile" to env["MODORI_KEYSTORE"]!!, "storePassword" to env["MODORI_KEYSTORE_PASSWORD"]!!, "keyAlias" to env["MODORI_KEY_ALIAS"]!!, "keyPassword" to env["MODORI_KEY_PASSWORD"]!!)
    } else {
        val file = File(System.getProperty("user.home"), ".config/modori-app/key.properties")
        if (!file.exists()) null else Properties().apply { file.inputStream().use { load(it) } }.let { p -> p.stringPropertyNames().associateWith { p.getProperty(it) } }
    }
}

android {
    // This source namespace also identifies the existing JNI entry point.
    namespace = "app.modori"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    testOptions { unitTests.isIncludeAndroidResources = true }
    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = file("application-id.txt").readText().trim()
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
        if (releaseKey != null) {
            create("release") {
                storeFile = file(releaseKey.getValue("storeFile"))
                storePassword = releaseKey.getValue("storePassword")
                keyAlias = releaseKey.getValue("keyAlias")
                keyPassword = releaseKey.getValue("keyPassword")
            }
        }
    }

    // Stored as they are, fonts are read straight from the package instead of being unpacked into memory.
    androidResources { noCompress += listOf("otf", "ttf", "riv") }

    buildTypes {
        release {
            signingConfig = signingConfigs.findByName("release")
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
    testImplementation("junit:junit:4.13.2")
    testImplementation("org.robolectric:robolectric:4.16.1")
    implementation("com.google.firebase:firebase-messaging:24.1.2")
    implementation("androidx.core:core:1.13.1")
}

// Robolectric inflates the actual RemoteViews layout, so package Flutter assets first.
tasks.configureEach {
    val variant = Regex("package(.+)UnitTestForUnitTest").matchEntire(name)?.groupValues?.get(1)
    if (variant != null) dependsOn("copyFlutterAssets$variant")
}

// Include only ABIs requested by Flutter. The worker and Flutter engine load
// the same library, even when Android starts a job in a cold process.
val coreRoot = rootProject.projectDir.resolve("../..").canonicalFile
val coreAbis = (findProperty("target-platform")?.toString() ?: "android-arm64,android-x64")
    .split(",").mapNotNull {
        when (it) {
            "android-arm64" -> "arm64-v8a"
            "android-x64" -> "x86_64"
            else -> null
        }
    }.distinct()
android.defaultConfig.ndk.abiFilters.addAll(coreAbis)
// Packages bring their libraries for every ABI. Without the core the app cannot run on the others.
android.packaging.jniLibs.excludes.addAll((listOf("armeabi-v7a", "x86", "x86_64", "arm64-v8a") - coreAbis.toSet()).map { "lib/$it/**" })
android.buildTypes.configureEach {
    val variant = name
    val directory = layout.buildDirectory.dir("modori/$variant")
    android.sourceSets.getByName(variant).jniLibs.srcDir(directory.get().asFile)
    val buildCore = tasks.register<Exec>("buildModori${variant.replaceFirstChar { it.uppercaseChar() }}") {
        workingDir(coreRoot)
        inputs.files(fileTree(coreRoot.resolve("crates/modori-core/src")), fileTree(coreRoot.resolve("crates/modori-protocol/src")), fileTree(coreRoot.resolve("crates/modori-art/src")))
        inputs.files("../../../Cargo.lock", "../../../Cargo.toml", "../../../crates/modori-core/Cargo.toml", "../../../crates/modori-core/build.rs", "../../../branding.json", "../../../crates/modori-protocol/Cargo.toml", "../../../crates/modori-art/Cargo.toml")
        inputs.property("abis", coreAbis)
        outputs.dir(directory)
        environment("ANDROID_NDK_HOME", androidComponents.sdkComponents.ndkDirectory.get().asFile.absolutePath)
        val flags = listOfNotNull(System.getenv("RUSTFLAGS"), "--remap-path-prefix=${System.getProperty("user.home")}=/home/build").joinToString(" ")
        inputs.property("rustFlags", flags)
        environment("RUSTFLAGS", flags)
        // The official build makes the core on other computers at the same time (scripts/build-public.sh
        // android-core) and names the folder it arrives in. It may arrive after this task starts.
        val prebuilt = System.getenv("MODORI_ANDROID_CORE").orEmpty()
        inputs.property("prebuilt", prebuilt)
        if (prebuilt.isNotEmpty() && variant == "release") {
            commandLine(listOf("bash", "scripts/release/take-android-core.sh", prebuilt, directory.get().asFile.absolutePath) + coreAbis)
        } else {
            val args = mutableListOf("cargo", "ndk", "-P", "24", "-o", directory.get().asFile.absolutePath)
            coreAbis.forEach { args.addAll(listOf("-t", it)) }
            args.addAll(listOf("build", "--locked", "-p", "modori-core"))
            if (variant != "debug") args.add("--release")
            commandLine(args)
        }
        doFirst { directory.get().asFile.deleteRecursively() }
    }
    tasks.matching { it.name == "merge${variant.replaceFirstChar { it.uppercaseChar() }}JniLibFolders" }
        .configureEach { dependsOn(buildCore) }
}
