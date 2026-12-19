buildscript {
    repositories {
        google()
        mavenCentral()
    }
    dependencies {
        classpath("org.jetbrains.kotlin:kotlin-gradle-plugin:2.0.0")
    }
}

plugins {
    id("org.jetbrains.kotlin.plugin.compose") version "2.0.0" apply false
}

allprojects {
    repositories {
        google()
        mavenCentral()
    }
    // Plugins ask for dynamic versions (home_widget: coroutines 1.+, glance
    // 1.+, work 2.+). Without this a fresh pre-release wins, like coroutines
    // 1.12.0-rc01 built with Kotlin 2.3, which this Kotlin cannot read; only
    // stable releases are picked for those.
    configurations.all {
        resolutionStrategy.componentSelection.all {
            val dynamic = candidate.group in setOf("org.jetbrains.kotlinx", "androidx.glance", "androidx.work")
            if (dynamic && Regex("(?i).*-(alpha|beta|rc|dev|eap)\\d*.*").matches(candidate.version)) {
                reject("pre-release")
            }
        }
    }
}

val newBuildDir: Directory =
    rootProject.layout.buildDirectory
        .dir("../../build")
        .get()
rootProject.layout.buildDirectory.value(newBuildDir)

subprojects {
    val newSubprojectBuildDir: Directory = newBuildDir.dir(project.name)
    project.layout.buildDirectory.value(newSubprojectBuildDir)
}
subprojects {
    project.evaluationDependsOn(":app")
}

subprojects {
    val alignJvm: Project.() -> Unit = {
        extensions.findByType(com.android.build.gradle.LibraryExtension::class.java)
            ?.compileOptions {
                sourceCompatibility = JavaVersion.VERSION_11
                targetCompatibility = JavaVersion.VERSION_11
            }
        tasks.withType<JavaCompile>().configureEach {
            sourceCompatibility = "11"; targetCompatibility = "11"
        }
        tasks.withType<org.jetbrains.kotlin.gradle.tasks.KotlinCompile>().configureEach {
            compilerOptions { jvmTarget.set(org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_11) }
        }
    }
    if (state.executed) alignJvm() else afterEvaluate { alignJvm() }
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}
