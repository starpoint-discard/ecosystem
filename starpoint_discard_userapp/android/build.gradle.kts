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

// mapbox_maps_flutter_mobile picks whether to apply the Kotlin plugin from the
// AGP major version: at AGP 9 it assumes Kotlin is built in and skips applying
// kotlin-android, then uses a `kotlin { }` block of its own.
//
// This project keeps built-in Kotlin off, because turning it on makes AGP 9
// reject every plugin in the graph that still applies KGP explicitly. So that
// subproject is left with no Kotlin plugin at all and fails evaluating its own
// build file with "Could not find method kotlin()".
//
// Applying it on that subproject's behalf is the narrow fix. It is hooked to the
// Android library plugin rather than applied directly, because kotlin-android
// requires the Android plugin to be in place first, and withId fires as soon as
// it is, which is still before the subproject's own `kotlin { }` block runs.
subprojects {
    if (name == "mapbox_maps_flutter_mobile") {
        plugins.withId("com.android.library") {
            apply(plugin = "org.jetbrains.kotlin.android")
        }
    }
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}
