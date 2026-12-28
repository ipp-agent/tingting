package com.tinghu.tingshu.player

import kotlin.math.abs
import kotlin.math.log10
import kotlin.math.roundToInt

/** 内置音效预设。名称兼容 SettingsStore（standard/voice/bass/treble/night）与接口契约（none/bass/clarity/vocal/night）。 */
internal enum class AudioEffectId(val presetId: String) {
    NONE("none"),
    BASS("bass"),
    CLARITY("clarity"),
    VOCAL("vocal"),
    NIGHT("night"),
}

/**
 * 纯逻辑：不触碰任何 Android API，可在 JVM 单测中直接验证。
 * 播放引擎只负责把这里的结算结果应用到 ExoPlayer / 系统音效对象。
 */
internal object PlayerLogic {
    const val MIN_SPEED = 0.5f
    const val MAX_SPEED = 3.0f
    const val MAX_VOLUME = 3.0f
    const val PROGRESS_INTERVAL_MS = 250L
    const val SLEEP_TICK_MS = 1_000L

    /** 睡眠定时最后 10 秒线性淡出。 */
    const val SLEEP_FADE_WINDOW_MS = 10_000L

    /** 兜底的移动端 UA（core.AppHttpClient.USER_AGENT 不可用或为空时使用）。 */
    const val FALLBACK_USER_AGENT =
        "Mozilla/5.0 (Linux; Android 13; Pixel 7) AppleWebKit/537.36 " +
            "(KHTML, like Gecko) Chrome/124.0.0.0 Mobile Safari/537.36"

    // ------------------------------------------------------------ 速率 / 音量

    fun clampSpeed(speed: Float): Float =
        if (speed.isNaN()) 1f else speed.coerceIn(MIN_SPEED, MAX_SPEED)

    /** setVolume 入参范围 0..3；NaN 回退到 1。 */
    fun clampVolume(volume: Float): Float =
        if (volume.isNaN()) 1f else volume.coerceIn(0f, MAX_VOLUME)

    /** 直接交给 ExoPlayer.setVolume 的部分（0..1）。>1 的增益交给 LoudnessEnhancer。 */
    fun playerVolume(volume: Float): Float = clampVolume(volume).coerceAtMost(1f)

    /** 音量倍率换算成的 dB 增益（仅 volume > 1 时非零）。 */
    fun boostDb(volume: Float): Double {
        val v = clampVolume(volume)
        return if (v > 1f) 20.0 * log10(v.toDouble()) else 0.0
    }

    /** 音量倍率换算成的毫贝（LoudnessEnhancer.setTargetGain 的单位，100 mB = 1 dB）。 */
    fun boostMillibels(volume: Float): Int = (boostDb(volume) * 100.0).roundToInt()

    // ------------------------------------------------------------ 音效

    private val REFERENCE_FREQUENCIES_HZ = doubleArrayOf(60.0, 230.0, 910.0, 3600.0, 14000.0)

    /** 各预设在各参考频点的均衡增益（dB），取自原 Dart 播放器设置。 */
    private val PRESET_BAND_GAINS_DB: Map<AudioEffectId, DoubleArray> = mapOf(
        AudioEffectId.NONE to doubleArrayOf(0.0, 0.0, 0.0, 0.0, 0.0),
        AudioEffectId.BASS to doubleArrayOf(5.0, 3.0, 0.0, -1.0, -1.0),
        AudioEffectId.CLARITY to doubleArrayOf(-1.0, 0.0, 1.0, 3.0, 4.0),
        AudioEffectId.VOCAL to doubleArrayOf(-3.0, -1.0, 3.5, 2.0, -1.0),
        AudioEffectId.NIGHT to doubleArrayOf(-3.0, -1.0, 1.0, 0.0, -2.0),
    )

    /** 预设自带的整体响度增益（dB），通过 LoudnessEnhancer 实现。 */
    private val PRESET_LOUDNESS_GAIN_DB: Map<AudioEffectId, Double> = mapOf(
        AudioEffectId.NONE to 0.0,
        AudioEffectId.BASS to 0.0,
        AudioEffectId.CLARITY to 0.0,
        AudioEffectId.VOCAL to 0.5,
        AudioEffectId.NIGHT to 1.5,
    )

    /**
     * 归一化音效名：none/standard/off/flat/空 → NONE；voice → VOCAL；treble/clear/high → CLARITY；
     * bass → BASS；night → NIGHT；其余未知值一律按 NONE 处理。
     */
    fun normalizeEffect(effect: String?): AudioEffectId {
        return when (effect?.trim()?.lowercase()) {
            "bass", "bassboost", "bass_boost", "low" -> AudioEffectId.BASS
            "clarity", "treble", "high", "clear", "highs" -> AudioEffectId.CLARITY
            "vocal", "voice", "vocal_boost", "voice_boost", "dialogue" -> AudioEffectId.VOCAL
            "night", "night_mode", "nightmode", "sleep" -> AudioEffectId.NIGHT
            else -> AudioEffectId.NONE
        }
    }

    fun presetBandGainsDb(effect: AudioEffectId): DoubleArray =
        PRESET_BAND_GAINS_DB.getValue(effect).copyOf()

    /**
     * 在参考频点之间按对数频率线性插值，返回 [frequencyHz] 处的均衡增益（dB）。
     * 低于 60Hz / 高于 14kHz 取端点值。
     */
    fun bandGainAt(effect: AudioEffectId, frequencyHz: Double): Double {
        if (frequencyHz.isNaN()) return 0.0
        val gains = PRESET_BAND_GAINS_DB.getValue(effect)
        val freqs = REFERENCE_FREQUENCIES_HZ
        if (frequencyHz <= freqs.first()) return gains.first()
        if (frequencyHz >= freqs.last()) return gains.last()
        for (i in 0 until freqs.size - 1) {
            val f0 = freqs[i]
            val f1 = freqs[i + 1]
            if (frequencyHz <= f1) {
                val g0 = gains[i]
                val g1 = gains[i + 1]
                if (abs(g1 - g0) < 1e-9) return g0
                if (abs(f1 - f0) < 1e-9) return g1
                val t = (kotlin.math.ln(frequencyHz) - kotlin.math.ln(f0)) /
                    (kotlin.math.ln(f1) - kotlin.math.ln(f0))
                return g0 + (g1 - g0) * t
            }
        }
        return gains.last()
    }

    fun presetLoudnessGainDb(effect: AudioEffectId): Double =
        PRESET_LOUDNESS_GAIN_DB.getValue(effect)

    /**
     * LoudnessEnhancer 目标增益（毫贝）。取「音量倍率带来的增益」与「预设自带响度增益」的较大值，
     * 避免两者叠加造成失真；为 0 时调用方应关闭 LoudnessEnhancer。
     */
    fun loudnessTargetMillibels(effect: AudioEffectId, volume: Float): Int {
        val boost = boostMillibels(volume)
        val preset = (presetLoudnessGainDb(effect) * 100.0).roundToInt()
        return maxOf(0, boost, preset)
    }

    // ------------------------------------------------------------ 片头 / 片尾

    /**
     * 开始播放时的起始位置：跳过片头。直播从 0 开始；已知时长时若片头长度不短于整章，
     * 则放弃跳过（从 0 播放），避免刚开播就触发片尾完成。
     */
    fun initialPlayPositionMs(introMs: Long, durationHintMs: Long?, live: Boolean): Long {
        if (live) return 0L
        val intro = introMs.coerceAtLeast(0L)
        if (intro == 0L) return 0L
        val hint = durationHintMs ?: 0L
        return if (hint > 0L && intro >= hint) 0L else intro
    }

    /**
     * 片尾边界：到达该位置即视为本章播完（暂停并回调 onCompleted）。
     * 未设置片尾（outroMs<=0）或时长未知时返回 null。
     * 与 Dart 实现一致：outroMs 不短于整章时边界为 1ms。
     */
    fun outroEndPositionMs(durationMs: Long, outroMs: Long): Long? {
        if (durationMs <= 0L || outroMs <= 0L) return null
        return if (durationMs > outroMs) durationMs - outroMs else 1L
    }

    fun shouldCompleteAtOutro(positionMs: Long, durationMs: Long, outroMs: Long): Boolean {
        val end = outroEndPositionMs(durationMs, outroMs) ?: return false
        return positionMs > 0L && positionMs >= end
    }

    // ------------------------------------------------------------ 睡眠定时

    /** 设置分钟级睡眠定时：返回到点时刻（elapsedRealtime 基准）；minutes<=0 表示关闭，返回 null。 */
    fun sleepDeadlineElapsedMs(nowElapsedMs: Long, minutes: Int): Long? {
        if (minutes <= 0) return null
        return nowElapsedMs + minutes.toLong() * 60_000L
    }

    /** 剩余毫秒；未开启（deadline 为 null）返回 null；已到点返回 0。 */
    fun sleepRemainingMs(deadlineElapsedMs: Long?, nowElapsedMs: Long): Long? {
        if (deadlineElapsedMs == null) return null
        return (deadlineElapsedMs - nowElapsedMs).coerceAtLeast(0L)
    }

    /**
     * 睡眠淡出增益：距到点不足 10 秒时按剩余时间线性衰减（剩余 5 秒 → 0.5，到点 → 0）；
     * 不在淡出窗口内返回 1。
     */
    fun sleepFadeGain(remainingMs: Long, fadeWindowMs: Long = SLEEP_FADE_WINDOW_MS): Float {
        if (fadeWindowMs <= 0L) return if (remainingMs > 0L) 1f else 0f
        if (remainingMs >= fadeWindowMs) return 1f
        if (remainingMs <= 0L) return 0f
        return (remainingMs.toDouble() / fadeWindowMs.toDouble()).toFloat().coerceIn(0f, 1f)
    }

    // ------------------------------------------------------------ 进度 / 跳转

    fun clampSeekTarget(targetMs: Long, durationMs: Long): Long {
        val nonNegative = targetMs.coerceAtLeast(0L)
        return if (durationMs > 0L) nonNegative.coerceAtMost(durationMs) else nonNegative
    }

    /** 把 exo 返回的位置/时长清洗成快照可用的值（负数/异常回退）。 */
    fun sanitizePosition(positionMs: Long, durationMs: Long): Long {
        val p = positionMs.coerceAtLeast(0L)
        return if (durationMs > 0L) p.coerceAtMost(durationMs) else p
    }

    // ------------------------------------------------------------ 请求头

    /**
     * 清洗请求头：去掉空 key、空 value、含换行的值（防止请求头注入/底层抛异常）；
     * 去掉 User-Agent（由工厂的 userAgent 单独设置，避免重复/大小写冲突），其余原样保留。
     */
    fun sanitizeHttpHeaders(headers: Map<String, String>): Map<String, String> {
        val result = LinkedHashMap<String, String>()
        for ((rawKey, rawValue) in headers) {
            val key = rawKey.trim()
            val value = rawValue.trim()
            if (key.isEmpty() || value.isEmpty()) continue
            if (key.equals("User-Agent", ignoreCase = true)) continue
            if (key.any { it == '\r' || it == '\n' } || value.any { it == '\r' || it == '\n' }) continue
            result[key] = value
        }
        return result
    }

    /** 优先取请求头里显式给出的 User-Agent，否则用 App 的默认 UA，再否则兜底 UA。 */
    fun resolveUserAgent(headers: Map<String, String>, defaultUserAgent: String?): String {
        val explicit = headers.entries
            .firstOrNull { it.key.trim().equals("User-Agent", ignoreCase = true) }
            ?.value?.trim()
        if (!explicit.isNullOrEmpty() && !explicit.contains('\r') && !explicit.contains('\n')) return explicit
        val fallback = defaultUserAgent?.trim().orEmpty()
        return fallback.ifEmpty { FALLBACK_USER_AGENT }
    }

    // ------------------------------------------------------------ 错误文案

    /**
     * 把播放异常映射为可读中文文案。纯字符串/类名判断，不依赖 media3/Android 类型。
     *
     * @param throwable 原始异常链（PlaybackException 的 cause 链）
     * @param httpCode 从异常链里取出的 HTTP 状态码（没有则 null）
     * @param errorCodeName media3 的 errorCodeName，如 ERROR_CODE_IO_NETWORK_CONNECTION_FAILED
     * @param fallback 原始 message，作为最后兜底
     */
    fun describePlaybackError(
        throwable: Throwable?,
        httpCode: Int? = null,
        errorCodeName: String? = null,
        fallback: String? = null,
    ): String {
        if (httpCode != null) {
            return when (httpCode) {
                404, 410 -> "音频地址不存在（$httpCode），可能已下架"
                401, 403 -> "音频地址拒绝访问（$httpCode），可能需要登录或已失效"
                408, 504 -> "音频服务器响应超时（$httpCode），请稍后重试"
                in 500..599 -> "音频服务器暂时不可用（$httpCode），请稍后重试"
                in 400..499 -> "音频地址请求失败（$httpCode），可能已失效"
                else -> "音频地址请求异常（$httpCode）"
            }
        }
        when (errorCodeName) {
            "ERROR_CODE_IO_NETWORK_CONNECTION_TIMEOUT" -> return "网络连接超时，请检查网络后重试"
            "ERROR_CODE_IO_NETWORK_CONNECTION_FAILED" -> return "网络连接失败，请检查网络后重试"
            "ERROR_CODE_IO_BAD_HTTP_STATUS" -> return "音频地址请求失败（HTTP 错误），可能已失效"
            "ERROR_CODE_IO_FILE_NOT_FOUND" -> return "音频地址不存在，可能已下架"
            "ERROR_CODE_IO_CLEARTEXT_NOT_PERMITTED" -> return "系统禁止明文 HTTP 播放，请检查网络安全配置"
            "ERROR_CODE_PARSING_CONTAINER_MALFORMED", "ERROR_CODE_PARSING_MANIFEST_MALFORMED" ->
                return "音频文件已损坏或格式异常"
            "ERROR_CODE_PARSING_CONTAINER_UNSUPPORTED", "ERROR_CODE_PARSING_MANIFEST_UNSUPPORTED" ->
                return "暂不支持该音频格式"
            "ERROR_CODE_DECODING_FAILED", "ERROR_CODE_DECODING_FORMAT_EXCEEDS_CAPABILITIES",
            "ERROR_CODE_DECODING_FORMAT_UNSUPPORTED", "ERROR_CODE_DECODING_RESOURCES_RECLAIMED" ->
                return "当前设备无法解码该音频"
        }

        var c: Throwable? = throwable
        var depth = 0
        while (c != null && depth < 12) {
            val name = c.javaClass.simpleName
            val text = c.message?.lowercase().orEmpty()
            when {
                name == "UnknownHostException" -> return "网络连接失败，请检查网络后重试"
                name == "SocketTimeoutException" -> return "网络连接超时，请检查网络后重试"
                name == "ConnectException" || name == "NoRouteToHostException" ||
                    name == "PortUnreachableException" -> return "网络连接失败，请检查网络后重试"
                name == "SSLException" || name == "SSLHandshakeException" || name == "SSLPeerUnverifiedException" ->
                    return "安全连接失败，请检查网络或证书后重试"
                name == "SocketException" || name == "InterruptedIOException" ||
                    name == "EOFException" || name == "IOException" ->
                    return if ("timeout" in text || "timed out" in text) {
                        "网络连接超时，请检查网络后重试"
                    } else {
                        "网络连接失败，请检查网络后重试"
                    }
                name == "UnrecognizedInputFormatException" || name == "ParserException" ||
                    name == "ContainerUnsupportedException" || "UnsupportedFormat" in name ->
                    return "音频格式无法识别或播放地址已失效"
                name == "FileNotFoundException" -> return "音频地址不存在，可能已下架"
                "404" in text -> return "音频地址不存在（404），可能已下架"
                "timeout" in text || "timed out" in text -> return "网络连接超时，请检查网络后重试"
                "unable to resolve host" in text || "failed to connect" in text ||
                    "connection refused" in text || "connection reset" in text ||
                    "connection closed" in text || "broken pipe" in text ||
                    "network is unreachable" in text -> return "网络连接失败，请检查网络后重试"
            }
            c = c.cause
            depth++
        }

        val raw = fallback?.trim().orEmpty()
        if (raw.isNotEmpty()) {
            val clipped = if (raw.length > 160) raw.take(160) + "…" else raw
            return "播放失败：$clipped"
        }
        return "播放失败，请稍后重试"
    }
}
