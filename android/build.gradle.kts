allprojects {
    buildscript {
        repositories {
            maven("https://maven.aliyun.com/repository/public")
            maven("https://maven.aliyun.com/repository/google")
            google()
            mavenCentral()
        }
    }
    repositories {
        maven("https://maven.aliyun.com/repository/public")
        maven("https://maven.aliyun.com/repository/google")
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
    // 老插件（keyboard_height_plugin 等）自带 compileSdk 31，被新 androidx 依赖顶回来。
    // projectsEvaluated 里再设已经太晚（被 Flutter 插件覆盖过），必须在 each project
    // 评估完的那一刻设。设不上就报警，不再静默。
    fun bumpCompileSdk() {
        val ext = extensions.findByName("android") ?: return
        val ok = runCatching {
            ext.javaClass.getMethod("compileSdkVersion", Int::class.javaPrimitiveType)
                .invoke(ext, 36)
        }.isSuccess
        if (!ok) logger.warn("panel: ${project.name} 的 compileSdk 没能抬到 36")
    }
    // :app 被 evaluationDependsOn 提前评估过了，对它再 afterEvaluate 会直接报错。
    if (state.executed) bumpCompileSdk() else afterEvaluate { bumpCompileSdk() }
}

// 有些老插件（keyboard_height_plugin 之类）还编译在 android-31 上，
// 新依赖要求 34+，这里统一抬到 36。
// 用反射调 compileSdkVersion，不依赖 AGP 的具体类型，插件换代也不会断。
gradle.projectsEvaluated {
    rootProject.subprojects.forEach { p ->
        val androidExt = p.extensions.findByName("android") ?: return@forEach
        // AGP 8 去掉了 compileSdkVersion(int)，改成 compileSdk 属性。
        // 原来的反射找不到方法又被 catch 吞掉，等于没生效——这里先按新签名设，
        // 不行再退回老签名；两种都失败才写一行日志，不再静默。
        val done = runCatching {
            androidExt.javaClass.getMethod("setCompileSdk", Int::class.javaObjectType)
                .invoke(androidExt, 36)
        }.isSuccess || runCatching {
            androidExt.javaClass
                .getMethod("compileSdkVersion", Int::class.javaPrimitiveType)
                .invoke(androidExt, 36)
        }.isSuccess
        if (!done) logger.warn("panel: 没能把 ${p.name} 的 compileSdk 抬到 36")
    }
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}
