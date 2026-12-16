// Kotlin disponível no script raiz para o ajuste do file_picker abaixo.
plugins {
    id("org.jetbrains.kotlin.android") apply false
}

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

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}

// file_picker 11.x: no AGP 9 ele deixa de aplicar o plugin Kotlin
// (conta com o "Kotlin embutido"), mas o Kotlin embutido precisa ficar
// desligado (android.builtInKotlin=false) enquanto outros plugins
// aplicam o Kotlin por conta própria. Sem isto, o código Kotlin dele não
// compila. Versões mais novas do file_picker exigem win32 6, que quebra
// a impressão USB no Windows (WindowsUsbPrinterService).
subprojects {
    if (project.name == "file_picker") {
        project.plugins.withId("com.android.library") {
            project.pluginManager.apply("org.jetbrains.kotlin.android")
            project.tasks
                .withType(org.jetbrains.kotlin.gradle.tasks.KotlinCompile::class.java)
                .configureEach {
                    compilerOptions.jvmTarget.set(org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17)
                }
        }
    }
}
