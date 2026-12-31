allprojects {
    repositories {
        google()
        mavenCentral()
    }
}

// Relocate build outputs to <flutter_project>/build so the Flutter tool can find
// them (getApkDirectory -> <flutter>/build/app/outputs/flutter-apk). Without this
// Gradle writes to android/app/build/outputs/flutter-apk and `flutter build apk`
// fails with "Gradle build failed to produce an .apk file". Matches the Flutter
// template's android-kotlin.tmpl/build.gradle.kts.tmpl.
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
    tasks.configureEach {
        if (name.contains("UnitTest")) enabled = false
    }
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}
