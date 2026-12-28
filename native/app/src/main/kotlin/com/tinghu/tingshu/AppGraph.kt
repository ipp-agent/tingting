package com.tinghu.tingshu

import android.content.Context

/**
 * 原生版的全局对象图（依赖容器）。
 * Application 启动时调用 [init]；[controller] 在首次访问时懒创建 AppController。
 */
object AppGraph {
    @Volatile
    private var appContext: Context? = null

    @Volatile
    private var appController: AppController? = null

    fun init(context: Context) {
        appContext = context.applicationContext
    }

    val context: Context
        get() = appContext ?: error("AppGraph 未初始化：请确认 TingshuApp 已在 AndroidManifest 中注册")

    val controller: AppController
        get() {
            appController?.let { return it }
            synchronized(this) {
                appController?.let { return it }
                val created = AppController(context)
                appController = created
                return created
            }
        }

    val isInitialized: Boolean
        get() = appContext != null
}
