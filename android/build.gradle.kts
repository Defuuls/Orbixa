allprojects {
    repositories {
        google()
        mavenCentral()
    }
}

val newBuildDir: Directory =
    rootProject.layout.buildDirectory
        .dir("../../build")
        .get()
rootProject.layout.buildDirectory.value(newBuildDir)

subprojects {
    if (project.name == "flutter_inappwebview_android") {
        val buildGradle = project.file("build.gradle")
        if (buildGradle.exists()) {
            val text = buildGradle.readText()
            if (text.contains("proguard-android.txt")) {
                buildGradle.writeText(
                    text.replace("proguard-android.txt", "proguard-android-optimize.txt")
                )
            }
        }
    }
    val newSubprojectBuildDir: Directory = newBuildDir.dir(project.name)
    project.layout.buildDirectory.value(newSubprojectBuildDir)
}
subprojects {
    project.evaluationDependsOn(":app")
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}
