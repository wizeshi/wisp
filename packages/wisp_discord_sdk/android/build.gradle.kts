group = "dev.wizeshi.wisp_discord_sdk"
version = "1.0-SNAPSHOT"

buildscript {
    val kotlinVersion = "2.4.0"
    repositories {
        google()
        mavenCentral()
    }

    dependencies {
        classpath("com.android.tools.build:gradle:9.1.0")
        classpath("org.jetbrains.kotlin:kotlin-gradle-plugin:$kotlinVersion")
    }
}

val discordMavenDir = project.file("../native/android/maven")

allprojects {
    repositories {
        google()
        mavenCentral()
        maven {
            url = uri(discordMavenDir)
        }
    }
}

rootProject.allprojects {
    repositories {
        maven {
            url = uri(discordMavenDir)
        }
    }
}

plugins {
    id("com.android.library")
}

android {
    namespace = "dev.wizeshi.wisp_discord_sdk"
    compileSdk = 37

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    sourceSets {
        getByName("main") {
            java.srcDirs("src/main/kotlin")
        }
    }

    defaultConfig {
        minSdk = 24

        externalNativeBuild {
            cmake {
                cppFlags("-std=c++20")
                arguments("-DANDROID_STL=c++_shared")
            }
        }
    }

    externalNativeBuild {
        cmake {
            path = file("../src/CMakeLists.txt")
        }
    }

    buildFeatures {
        prefab = true
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

dependencies {
    implementation("com.discord.socialsdk:discord_partner_sdk:1.10.19337")
    implementation("androidx.browser:browser:1.8.0")
}
