import com.google.protobuf.gradle.id

plugins {
    kotlin("jvm") version "2.5.0"
    kotlin("plugin.compose") version "2.5.0"
    id("org.jetbrains.compose") version "1.13.0"
    id("com.google.protobuf") version "0.10.1"
}

val grpcVersion = "1.86.0"
val protobufVersion = "4.37.1"

kotlin {
    jvmToolchain(21)
}

dependencies {
    implementation(compose.desktop.currentOs)
    implementation("org.jetbrains.compose.material3:material3:1.13.0")
    implementation("org.jetbrains.compose.material:material-icons-core:1.7.3")
    implementation("org.jetbrains.kotlinx:kotlinx-coroutines-swing:1.11.0")

    implementation("io.grpc:grpc-netty-shaded:$grpcVersion")
    implementation("io.grpc:grpc-protobuf:$grpcVersion")
    implementation("io.grpc:grpc-stub:$grpcVersion")
    implementation("com.google.protobuf:protobuf-java:$protobufVersion")
    compileOnly("org.apache.tomcat:annotations-api:6.0.53") // The generated gRPC code still names @Generated.
}

// Generates the Java client of the emulator from the same .proto file that the Swift app uses.
protobuf {
    protoc { artifact = "com.google.protobuf:protoc:$protobufVersion" }
    plugins {
        id("grpc") { artifact = "io.grpc:protoc-gen-grpc-java:$grpcVersion" }
    }
    generateProtoTasks {
        all().forEach { task ->
            task.plugins { id("grpc") }
        }
    }
}

compose.desktop {
    application {
        mainClass = "local.emuviewer.prototype.MainKt"
        // Run and package with the same JDK 21 that compiles the code, not whatever JAVA_HOME points to.
        javaHome = javaToolchains.launcherFor { languageVersion = JavaLanguageVersion.of(21) }
            .get().metadata.installationPath.asFile.absolutePath
        // The name in the Mac menu bar and the Dock when started with `gradlew run`; the packaged app uses packageName.
        jvmArgs += listOf("-Xdock:name=EmuViewer CMP", "-Dapple.awt.application.name=EmuViewer CMP")
        nativeDistributions {
            packageName = "EmuViewer CMP Prototype"
            packageVersion = "1.0.0"
            modules("jdk.unsupported") // gRPC's Netty falls back to slower buffers without it.
            macOS {
                bundleID = "local.emuviewer.cmpprototype" // Kept apart from the real app.
            }
        }
    }
}
