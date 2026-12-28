package com.tinghu.tingshu.sources

import com.tinghu.tingshu.core.Book
import com.tinghu.tingshu.core.Chapter
import com.tinghu.tingshu.core.ContentSource
import com.tinghu.tingshu.core.Playable

/** 占位数据源基类：真实实现替换前保证默认注册表可编译。 */
open class PlaceholderSource(
    override val id: String,
    override val name: String,
    override val description: String = "",
) : ContentSource {
    override val supportsSearch: Boolean = false
    override val supportsCatalog: Boolean = false

    override suspend fun resolve(book: Book, chapter: Chapter): Playable =
        throw UnsupportedOperationException("$name：该数据源正在移植中")
}
