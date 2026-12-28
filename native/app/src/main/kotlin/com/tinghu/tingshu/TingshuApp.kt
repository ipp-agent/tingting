package com.tinghu.tingshu

import android.app.Application

/**
 * 原生 Kotlin 版拾音听书的应用入口。
 *
 * 后续全局控制器（书源、存储、播放器）会挂在 [AppGraph] 单例上，由 Compose 界面通过
 * `LocalApp` 获取；这里先保留 Application 子类，便于 Media3 播放服务与通知渠道初始化。
 */
class TingshuApp : Application() {
    override fun onCreate() {
        super.onCreate()
        AppGraph.init(this)
    }
}
