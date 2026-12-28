package com.tinghu.tingshu.sources.dynamic

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.doubleOrNull
import kotlinx.serialization.json.longOrNull
import org.json.JSONArray
import org.json.JSONObject
import java.net.URI

/**
 * 规则求值：URL 模板、JSON 路径、正则取值。
 *
 * 与 Dart 版 `lib/sources/dynamic/rule_engine.dart` 行为一致，全部是纯函数：
 * * 模板：`{keyword}`（已 URL 编码）、`{keywordRaw}`、`{id}`、`{category}`、
 *   `{page}`、`{chapterUrl}`；
 * * JSON 路径：`$.data.list[*].title`、`$.data[0].name`；
 * * 正则：`regex:"audio":"([^"]+)"`（取第一个匹配，有分组取第 1 组）；
 * * 其他字符串按字面值处理，同样会做占位符替换。
 *
 * 引擎内部统一使用普通 Kotlin 值（`Map` / `List` / `String` / `Long` / `Double` /
 * `Boolean` / `null`），同时也接受 [JSONObject] / [JSONArray] 作为输入。
 */
object RuleEngine {
    private val placeholderPattern = Regex("""\{(\w+)\}""")
    private val pathTokenPattern = Regex("""\.([A-Za-z0-9_\-]+)|\[(\d+|\*)\]""")
    /** Dart `Uri._unreservedMask`：RFC 3986 unreserved，仅 `A-Za-z0-9-._~`。 */
    private val unreservedChars =
        "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~"
    private const val HEX = "0123456789ABCDEF"

    /** 对应 Dart 的 `RuleEngine.fill`：替换 `{key}`，未知占位符原样保留。 */
    fun fill(template: String, vars: Map<String, String>): String =
        placeholderPattern.replace(template) { match ->
            val key = match.groupValues[1]
            if (key.endsWith("Raw")) {
                val base = key.substring(0, key.length - 3)
                vars["$base|raw"] ?: match.value
            } else {
                vars[key] ?: match.value
            }
        }

    /**
     * 解析 JSON 路径。带 `[*]` 时返回 List（可能为空），否则返回单值或 null。
     *
     * 行为逐条对齐 Dart：路径不以 `$` 开头返回 null；`$` 返回根；`[*]` 进入
     * 「列表模式」并展开；下标越界 / 非数字返回 null；列表模式下按字段取值会
     * 过滤掉 null 并保持为列表。
     */
    fun path(root: Any?, expression: String): Any? {
        val expr = expression.trim()
        if (!expr.startsWith("\$")) return null
        // 与 Dart 一致：`$` 直接返回传入的根（不做规范化），其余路径才规范化。
        if (expr == "\$") return root
        val normalized = normalizeJson(root)

        var current: Any? = normalized
        var listMode = false
        val collected = ArrayList<Any?>()

        for (token in tokenizePath(expr.substring(1))) {
            if (token == "[*]") {
                if (current !is List<*>) return if (listMode) collected else null
                if (listMode) {
                    // 列表模式下再次展开：把嵌套列表拍平（非列表项原样保留）。
                    val next = ArrayList<Any?>()
                    for (item in current) {
                        if (item is List<*>) next.addAll(item) else next.add(item)
                    }
                    current = next
                } else {
                    listMode = true
                    collected.clear()
                    collected.addAll(current)
                    current = collected
                }
                continue
            }
            if (token.startsWith("[") && token.endsWith("]")) {
                val index = token.substring(1, token.length - 1).toIntOrNull() ?: -1
                if (index < 0) return null
                if (current is List<*> && index < current.size) {
                    current = current[index]
                } else {
                    return null
                }
                continue
            }
            val key = if (token.startsWith(".")) token.substring(1) else token
            if (current is List<*>) {
                val next = ArrayList<Any?>()
                for (item in current) {
                    val value = read(item, key)
                    if (value != null) next.add(value)
                }
                current = next
            } else {
                current = read(current, key)
                if (current == null) return null
            }
        }
        return current
    }

    private fun read(node: Any?, key: String): Any? =
        if (node is Map<*, *>) node[key] else null

    private fun tokenizePath(body: String): List<String> {
        val tokens = ArrayList<String>()
        for (match in pathTokenPattern.findAll(body)) {
            val group = match.groupValues
            if (group[1].isNotEmpty()) {
                tokens.add(".${group[1]}")
            } else {
                val inner = group[2]
                tokens.add(if (inner == "*") "[*]" else "[$inner]")
            }
        }
        return tokens
    }

    /** 把任意值转成字符串；Map/List 会转成紧凑 JSON，便于正则继续处理。 */
    fun stringify(value: Any?): String = when (val normalized = normalizeJson(value)) {
        null -> ""
        is String -> normalized
        is Number, is Boolean -> normalized.toString()
        is Map<*, *>, is List<*> -> jsonEncode(normalized)
        else -> normalized.toString()
    }

    /**
     * 从一段文本里按正则取值：取第一个匹配；模式里有分组就取第 1 组，
     * 否则取整个匹配。`regex:` 前缀可有可无（与 Dart 一致），模式非法返回 null。
     */
    fun regex(text: String, pattern: String): String? {
        val source = if (pattern.startsWith("regex:")) pattern.substring(6) else pattern
        if (source.isEmpty()) return null
        return try {
            val match = Regex(source, RegexOption.DOT_MATCHES_ALL).find(text) ?: return null
            if (match.groups.size > 1) match.groups[1]?.value else match.value
        } catch (_: Exception) {
            null
        }
    }

    /**
     * 对单个条目求值：
     * * `$...` → JSON 路径（结果再 stringify；路径缺失返回 null）；
     * * `regex:...` → 对 block 的字符串形式按正则取值（不做占位符替换）；
     * * 其它 → 替换占位符后的字面值（结果为空串返回 null）。
     */
    fun extract(
        block: Any?,
        rule: String,
        vars: Map<String, String> = emptyMap(),
    ): String? {
        val expr = rule.trim()
        if (expr.isEmpty()) return null
        if (expr.startsWith("\$")) {
            val value = path(block, expr) ?: return null
            return stringify(value)
        }
        if (expr.startsWith("regex:")) {
            return regex(stringify(block), expr)
        }
        val filled = fill(expr, vars)
        return if (filled.isEmpty()) null else filled
    }

    /**
     * 把列表规则展开成条目列表：JSON 数组 / JSON 路径结果，或正则切出的片段。
     * 正则模式有分组时每项取第 1 组（未参与匹配按空串），否则取整个匹配。
     * JSON 解析失败或模式非法返回空列表。
     */
    fun items(text: String, rule: String): List<Any?> {
        val expr = rule.trim()
        if (expr.isEmpty()) return emptyList()
        if (expr.startsWith("regex:")) {
            val pattern = expr.substring(6)
            return try {
                Regex(pattern, RegexOption.DOT_MATCHES_ALL).findAll(text)
                    .map { match ->
                        if (match.groups.size > 1) match.groups[1]?.value ?: "" else match.value
                    }
                    .toList()
            } catch (_: Exception) {
                emptyList()
            }
        }
        val decoded = try {
            parseJson(text)
        } catch (_: Throwable) {
            return emptyList()
        }
        return when (val value = path(decoded, expr)) {
            is List<*> -> value.toList()
            null -> emptyList()
            else -> listOf(value)
        }
    }

    /**
     * 相对地址补成绝对地址，对应 Dart 的 `RuleEngine.absolute`：
     * 空串 → 空串；`http...` 原样；`//...` 补 `https:`；`/...` 拼 home 的
     * scheme://authority；其余按 home 做 URI resolve。home 不是合法 URI 时原样返回。
     */
    fun absolute(home: String, value: String): String {
        val url = value.trim()
        if (url.isEmpty()) return ""
        if (url.startsWith("http")) return url
        if (url.startsWith("//")) return "https:$url"
        val base = parseUri(home) ?: return url
        if (url.startsWith("/")) {
            val scheme = base.scheme ?: return url
            val authority = base.rawAuthority ?: return url
            return "$scheme://$authority$url"
        }
        return try {
            base.resolve(url).toString()
        } catch (_: Throwable) {
            url
        }
    }

    private fun parseUri(text: String): URI? = try {
        URI(text)
    } catch (_: Throwable) {
        null
    }

    /**
     * Dart `Uri.encodeQueryComponent` 的等价实现：UTF-8 百分号编码，
     * 空格编码为 `+`，只保留 `A-Za-z0-9-._~`（RFC 3986 unreserved），
     * `!*'()` 等一律百分号编码，十六进制用大写。
     */
    fun encodeQueryComponent(value: String): String {
        val bytes = value.toByteArray(Charsets.UTF_8)
        val sb = StringBuilder(bytes.size * 3)
        for (byte in bytes) {
            val b = byte.toInt() and 0xFF
            if (b == 0x20) {
                sb.append('+')
            } else if (b < 0x80 && unreservedChars.indexOf(b.toChar()) >= 0) {
                sb.append(b.toChar())
            } else {
                sb.append('%').append(HEX[b shr 4]).append(HEX[b and 0x0F])
            }
        }
        return sb.toString()
    }

    /** 严格 JSON 解析（与 Dart `jsonDecode` 相同：只接受标准 JSON 文本）。 */
    internal fun parseJson(text: String): Any? = fromJsonElement(Json.parseToJsonElement(text))

    private fun fromJsonElement(element: JsonElement): Any? = when (element) {
        is JsonNull -> null
        is JsonObject -> LinkedHashMap<String, Any?>().apply {
            element.forEach { (key, value) -> put(key, fromJsonElement(value)) }
        }
        is JsonArray -> element.map { fromJsonElement(it) }
        is JsonPrimitive -> when {
            element.isString -> element.content
            element.booleanOrNull != null -> element.booleanOrNull
            element.longOrNull != null -> element.longOrNull
            element.doubleOrNull != null -> element.doubleOrNull
            else -> element.content
        }
    }

    /** 把 JSONObject / JSONArray / Map / List 统一成 Kotlin 普通值（可参与 JSON 编码与路径求值）。 */
    internal fun normalizeJson(value: Any?): Any? = when (value) {
        null, JSONObject.NULL -> null
        is JSONObject -> LinkedHashMap<String, Any?>().apply {
            val keys = value.keys()
            while (keys.hasNext()) {
                val key = keys.next()
                put(key, normalizeJson(value.opt(key)))
            }
        }
        is JSONArray -> ArrayList<Any?>().apply {
            for (index in 0 until value.length()) add(normalizeJson(value.opt(index)))
        }
        is Map<*, *> -> LinkedHashMap<String, Any?>().apply {
            for ((key, item) in value) put(key?.toString() ?: "null", normalizeJson(item))
        }
        is List<*> -> value.map { normalizeJson(it) }
        else -> value
    }

    /** 紧凑 JSON 编码（不转义非 ASCII、不转义 `/`，与 Dart `jsonEncode` 一致）。 */
    internal fun jsonEncode(value: Any?): String = StringBuilder().also { appendJson(it, value) }.toString()

    /** 带缩进的 JSON 编码，对应 Dart `JsonEncoder.withIndent('  ')`（空容器写成 `{}` / `[]`）。 */
    internal fun jsonEncodePretty(value: Any?, indent: String = "  "): String =
        StringBuilder().also { appendJsonPretty(it, normalizeJson(value), indent, 0) }.toString()

    private fun appendJsonPretty(sb: StringBuilder, value: Any?, indent: String, depth: Int) {
        when (value) {
            null -> sb.append("null")
            is String -> appendJsonString(sb, value)
            is Boolean -> sb.append(value)
            is Number -> sb.append(value.toString())
            is Map<*, *> -> {
                if (value.isEmpty()) {
                    sb.append("{}")
                    return
                }
                sb.append("{\n")
                var first = true
                for ((key, item) in value) {
                    if (!first) sb.append(",\n")
                    first = false
                    sb.append(indent.repeat(depth + 1))
                    appendJsonString(sb, key?.toString() ?: "null")
                    sb.append(": ")
                    appendJsonPretty(sb, item, indent, depth + 1)
                }
                sb.append('\n').append(indent.repeat(depth)).append('}')
            }
            is List<*> -> {
                if (value.isEmpty()) {
                    sb.append("[]")
                    return
                }
                sb.append("[\n")
                value.forEachIndexed { index, item ->
                    if (index > 0) sb.append(",\n")
                    sb.append(indent.repeat(depth + 1))
                    appendJsonPretty(sb, item, indent, depth + 1)
                }
                sb.append('\n').append(indent.repeat(depth)).append(']')
            }
            else -> appendJsonString(sb, value.toString())
        }
    }

    private fun appendJson(sb: StringBuilder, value: Any?) {
        when (val normalized = normalizeJson(value)) {
            null -> sb.append("null")
            is String -> appendJsonString(sb, normalized)
            is Boolean -> sb.append(normalized)
            is Number -> sb.append(normalized.toString())
            is Map<*, *> -> {
                sb.append('{')
                var first = true
                for ((key, item) in normalized) {
                    if (!first) sb.append(',')
                    first = false
                    appendJsonString(sb, key?.toString() ?: "null")
                    sb.append(':')
                    appendJson(sb, item)
                }
                sb.append('}')
            }
            is List<*> -> {
                sb.append('[')
                normalized.forEachIndexed { index, item ->
                    if (index > 0) sb.append(',')
                    appendJson(sb, item)
                }
                sb.append(']')
            }
            else -> appendJsonString(sb, normalized.toString())
        }
    }

    private fun appendJsonString(sb: StringBuilder, text: String) {
        sb.append('"')
        for (ch in text) {
            when (ch) {
                '"' -> sb.append("\\\"")
                '\\' -> sb.append("\\\\")
                '\b' -> sb.append("\\b")
                '\u000C' -> sb.append("\\f")
                '\n' -> sb.append("\\n")
                '\r' -> sb.append("\\r")
                '\t' -> sb.append("\\t")
                else -> {
                    if (ch.code < 0x20) {
                        sb.append("\\u").append(ch.code.toString(16).padStart(4, '0'))
                    } else {
                        sb.append(ch)
                    }
                }
            }
        }
        sb.append('"')
    }
}
