import org.jetbrains.kotlin.gradle.tasks.KotlinCompile

allprojects {
    repositories {
        maven("https://maven.aliyun.com/repository/google")
        google()
        mavenCentral()
        maven("https://jitpack.io")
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
    if (name == "receive_sharing_intent") {
        // This legacy plugin does not declare kotlinOptions.jvmTarget. Kotlin 2
        // defaults to 17 while its Android Java task stays on 1.8, so align only
        // this missing Kotlin target without changing other plugins' paired targets.
        tasks.withType<KotlinCompile>().configureEach {
            kotlinOptions.jvmTarget = JavaVersion.VERSION_1_8.toString()
        }
    }

    configurations.configureEach {
        resolutionStrategy.eachDependency {
            if (requested.group == "androidx.test" && requested.name == "runner") {
                useVersion("1.7.0")
                because("Flutter integration_test declares 1.2+, which requires flaky Maven metadata during release builds.")
            }
            if (requested.group == "androidx.test" && requested.name == "rules") {
                useVersion("1.7.0")
                because("Flutter integration_test declares 1.2+, which requires flaky Maven metadata during release builds.")
            }
            if (requested.group == "androidx.test.espresso" && requested.name == "espresso-core") {
                useVersion("3.7.0")
                because("Flutter integration_test declares 3.2+, which requires flaky Maven metadata during release builds.")
            }
        }
    }
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}
