import com.android.build.gradle.BaseExtension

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
    val newSubprojectBuildDir: Directory = newBuildDir.dir(project.name)
    project.layout.buildDirectory.value(newSubprojectBuildDir)
}
subprojects {
    project.evaluationDependsOn(":app")
}

// flutter_pcm_sound (y plugins viejos) fijan compileSdk 33; AndroidX exige 34+.
subprojects {
    fun bumpCompileSdk() {
        extensions.findByType(BaseExtension::class.java)?.let { androidExt ->
            val current =
                androidExt.compileSdkVersion
                    ?.removePrefix("android-")
                    ?.toIntOrNull()
                    ?: 0
            if (current < 36) {
                androidExt.compileSdkVersion(36)
            }
        }
    }

    // evaluationDependsOn(":app") puede dejar el proyecto ya evaluado.
    if (state.executed) {
        bumpCompileSdk()
    } else {
        afterEvaluate { bumpCompileSdk() }
    }
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}
