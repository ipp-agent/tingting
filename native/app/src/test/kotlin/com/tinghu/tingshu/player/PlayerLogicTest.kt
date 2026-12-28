package com.tinghu.tingshu.player

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.IOException
import java.net.SocketException
import java.net.SocketTimeoutException
import java.net.UnknownHostException

/**
 * PlayerLogic 的纯 JVM 单测：不依赖 Android / media3，只覆盖可独立验证的逻辑
 * （快照默认值、音量/速率夹取、音效映射与插值、片头片尾位置、睡眠定时换算、错误文案映射、请求头清洗）。
 */
class PlayerLogicTest {

    // ------------------------------------------------------------ 快照契约

    @Test
    fun snapshotDefaults_matchUiContract() {
        val s = PlayerSnapshot()
        assertNull(s.bookId)
        assertNull(s.chapterId)
        assertEquals("", s.bookTitle)
        assertEquals("", s.chapterTitle)
        assertEquals("", s.coverUrl)
        assertFalse(s.playing)
        assertFalse(s.buffering)
        assertFalse(s.live)
        assertEquals(0L, s.positionMs)
        assertEquals(0L, s.durationMs)
        assertEquals(1f, s.speed)
        assertNull(s.sleepRemainingMs)
        assertFalse(s.sleepAtChapterEnd)
        assertNull(s.error)
    }

    @Test
    fun snapshotCopy_isImmutableValueSemantics() {
        val base = PlayerSnapshot(bookId = "b1", chapterTitle = "第一章", playing = true, sleepRemainingMs = 60_000L)
        val paused = base.copy(playing = false)
        assertTrue(base.playing)
        assertFalse(paused.playing)
        assertEquals(base.bookId, paused.bookId)
        assertEquals(60_000L, paused.sleepRemainingMs)
    }

    // ------------------------------------------------------------ 速率 / 音量

    @Test
    fun speed_isClampedToSupportedRange() {
        assertEquals(1f, PlayerLogic.clampSpeed(1f))
        assertEquals(0.5f, PlayerLogic.clampSpeed(0.1f))
        assertEquals(3f, PlayerLogic.clampSpeed(9f))
        assertEquals(1f, PlayerLogic.clampSpeed(Float.NaN))
        assertEquals(1.25f, PlayerLogic.clampSpeed(1.25f))
    }

    @Test
    fun volume_isClampedAndSplitBetweenExoPlayerAndLoudnessEnhancer() {
        assertEquals(0f, PlayerLogic.clampVolume(-1f))
        assertEquals(0.5f, PlayerLogic.clampVolume(0.5f))
        assertEquals(3f, PlayerLogic.clampVolume(5f))
        assertEquals(1f, PlayerLogic.clampVolume(Float.NaN))

        // 0..1 直接交给 ExoPlayer；>1 时 ExoPlayer 音量封顶 1，其余通过增益补偿。
        assertEquals(0.7f, PlayerLogic.playerVolume(0.7f))
        assertEquals(1f, PlayerLogic.playerVolume(2f))
        assertEquals(0.0, PlayerLogic.boostDb(1f), 1e-6)
        assertEquals(6.0206, PlayerLogic.boostDb(2f), 1e-3)
        assertEquals(9.5424, PlayerLogic.boostDb(3f), 1e-3)
        assertEquals(0, PlayerLogic.boostMillibels(1f))
        assertEquals(602, PlayerLogic.boostMillibels(2f))
        assertEquals(954, PlayerLogic.boostMillibels(3f))
        assertEquals(0, PlayerLogic.boostMillibels(0f))
    }

    // ------------------------------------------------------------ 音效

    @Test
    fun normalizeEffect_acceptsContractAndSettingsIds() {
        assertEquals(AudioEffectId.NONE, PlayerLogic.normalizeEffect("none"))
        assertEquals(AudioEffectId.NONE, PlayerLogic.normalizeEffect("standard"))
        assertEquals(AudioEffectId.NONE, PlayerLogic.normalizeEffect(""))
        assertEquals(AudioEffectId.NONE, PlayerLogic.normalizeEffect(null))
        assertEquals(AudioEffectId.NONE, PlayerLogic.normalizeEffect("unknown-effect"))
        assertEquals(AudioEffectId.BASS, PlayerLogic.normalizeEffect("bass"))
        assertEquals(AudioEffectId.BASS, PlayerLogic.normalizeEffect(" BASS "))
        assertEquals(AudioEffectId.CLARITY, PlayerLogic.normalizeEffect("clarity"))
        assertEquals(AudioEffectId.CLARITY, PlayerLogic.normalizeEffect("treble"))
        assertEquals(AudioEffectId.VOCAL, PlayerLogic.normalizeEffect("vocal"))
        assertEquals(AudioEffectId.VOCAL, PlayerLogic.normalizeEffect("voice"))
        assertEquals(AudioEffectId.NIGHT, PlayerLogic.normalizeEffect("night"))
        assertEquals("none", AudioEffectId.NONE.presetId)
        assertEquals("vocal", AudioEffectId.VOCAL.presetId)
    }

    @Test
    fun bandGain_interpolatesLogFrequencyAndHoldsEndpoints() {
        // 参考频点处等于预设增益
        assertEquals(5.0, PlayerLogic.bandGainAt(AudioEffectId.BASS, 60.0), 1e-9)
        assertEquals(3.0, PlayerLogic.bandGainAt(AudioEffectId.BASS, 230.0), 1e-9)
        assertEquals(-1.0, PlayerLogic.bandGainAt(AudioEffectId.BASS, 14_000.0), 1e-9)
        // 端点外保持端点值
        assertEquals(5.0, PlayerLogic.bandGainAt(AudioEffectId.BASS, 20.0), 1e-9)
        assertEquals(-1.0, PlayerLogic.bandGainAt(AudioEffectId.BASS, 20_000.0), 1e-9)
        // 对数插值：60Hz(5dB) 与 230Hz(3dB) 的几何中点应恰为 4dB
        val geometricMid = kotlin.math.sqrt(60.0 * 230.0)
        assertEquals(4.0, PlayerLogic.bandGainAt(AudioEffectId.BASS, geometricMid), 1e-6)
        // 各预设彼此不同，且 none 全为 0
        assertEquals(-3.0, PlayerLogic.bandGainAt(AudioEffectId.NIGHT, 60.0), 1e-9)
        assertEquals(0.0, PlayerLogic.bandGainAt(AudioEffectId.NONE, 1000.0), 1e-9)
        assertEquals(-1.0, PlayerLogic.bandGainAt(AudioEffectId.CLARITY, 60.0), 1e-9)
        assertEquals(4.0, PlayerLogic.bandGainAt(AudioEffectId.CLARITY, 14_000.0), 1e-9)
        // presetBandGainsDb 返回副本，修改不影响预设
        val gains = PlayerLogic.presetBandGainsDb(AudioEffectId.BASS)
        gains[0] = 99.0
        assertEquals(5.0, PlayerLogic.bandGainAt(AudioEffectId.BASS, 60.0), 1e-9)
    }

    @Test
    fun loudnessTarget_takesMaxOfVolumeBoostAndPresetGain() {
        // 无预设、音量为 1 → 不启用 LoudnessEnhancer
        assertEquals(0, PlayerLogic.loudnessTargetMillibels(AudioEffectId.NONE, 1f))
        // 音量 2x → 602mB；音量 3x → 954mB
        assertEquals(602, PlayerLogic.loudnessTargetMillibels(AudioEffectId.NONE, 2f))
        assertEquals(954, PlayerLogic.loudnessTargetMillibels(AudioEffectId.NONE, 3f))
        // 预设自带响度补偿（night 1.5dB = 150mB），与音量增益取较大值而非叠加
        assertEquals(150, PlayerLogic.loudnessTargetMillibels(AudioEffectId.NIGHT, 1f))
        assertEquals(602, PlayerLogic.loudnessTargetMillibels(AudioEffectId.NIGHT, 2f))
        assertEquals(50, PlayerLogic.loudnessTargetMillibels(AudioEffectId.VOCAL, 1f))
        assertEquals(0, PlayerLogic.loudnessTargetMillibels(AudioEffectId.BASS, 1f))
        // 静音时不应有增益
        assertEquals(0, PlayerLogic.loudnessTargetMillibels(AudioEffectId.NONE, 0f))
    }

    // ------------------------------------------------------------ 片头 / 片尾

    @Test
    fun initialPosition_skipsIntroButNotForLiveOrTooShortChapters() {
        assertEquals(0L, PlayerLogic.initialPlayPositionMs(0L, 600_000L, false))
        assertEquals(15_000L, PlayerLogic.initialPlayPositionMs(15_000L, 600_000L, false))
        // 未知时长时仍跳片头
        assertEquals(15_000L, PlayerLogic.initialPlayPositionMs(15_000L, null, false))
        assertEquals(15_000L, PlayerLogic.initialPlayPositionMs(15_000L, 0L, false))
        // 片头不短于整章（或等于）→ 放弃跳过，避免一开播就触发片尾
        assertEquals(0L, PlayerLogic.initialPlayPositionMs(15_000L, 15_000L, false))
        assertEquals(0L, PlayerLogic.initialPlayPositionMs(15_000L, 10_000L, false))
        // 直播永远从头开始
        assertEquals(0L, PlayerLogic.initialPlayPositionMs(15_000L, 600_000L, true))
        // 负数片头按 0 处理
        assertEquals(0L, PlayerLogic.initialPlayPositionMs(-5_000L, 600_000L, false))
    }

    @Test
    fun outroEnd_isDurationMinusOutroWithEdgeCases() {
        assertEquals(570_000L, PlayerLogic.outroEndPositionMs(600_000L, 30_000L))
        // 与 Dart 实现一致：outro 不短于整章时边界为 1ms
        assertEquals(1L, PlayerLogic.outroEndPositionMs(30_000L, 30_000L))
        assertEquals(1L, PlayerLogic.outroEndPositionMs(10_000L, 30_000L))
        assertNull(PlayerLogic.outroEndPositionMs(600_000L, 0L))
        assertNull(PlayerLogic.outroEndPositionMs(600_000L, -1L))
        assertNull(PlayerLogic.outroEndPositionMs(0L, 30_000L))
        assertNull(PlayerLogic.outroEndPositionMs(-100L, 30_000L))
    }

    @Test
    fun shouldCompleteAtOutro_onlyAfterCrossingBoundary() {
        assertFalse(PlayerLogic.shouldCompleteAtOutro(0L, 600_000L, 30_000L))
        assertFalse(PlayerLogic.shouldCompleteAtOutro(569_999L, 600_000L, 30_000L))
        assertTrue(PlayerLogic.shouldCompleteAtOutro(570_000L, 600_000L, 30_000L))
        assertTrue(PlayerLogic.shouldCompleteAtOutro(599_000L, 600_000L, 30_000L))
        // 未设置片尾 / 时长未知 → 永不触发
        assertFalse(PlayerLogic.shouldCompleteAtOutro(599_000L, 600_000L, 0L))
        assertFalse(PlayerLogic.shouldCompleteAtOutro(5_000L, 0L, 30_000L))
    }

    // ------------------------------------------------------------ 睡眠定时

    @Test
    fun sleepTimer_deadlineAndRemaining() {
        assertNull(PlayerLogic.sleepDeadlineElapsedMs(1_000L, 0))
        assertNull(PlayerLogic.sleepDeadlineElapsedMs(1_000L, -5))
        assertEquals(1_000L + 30 * 60_000L, PlayerLogic.sleepDeadlineElapsedMs(1_000L, 30))
        assertEquals(1_000L + 60_000L, PlayerLogic.sleepDeadlineElapsedMs(1_000L, 1))

        assertNull(PlayerLogic.sleepRemainingMs(null, 5_000L))
        assertEquals(3_000L, PlayerLogic.sleepRemainingMs(5_000L, 2_000L))
        assertEquals(1_000L, PlayerLogic.sleepRemainingMs(5_000L, 4_000L))
        // 到点及过期都不返回负数
        assertEquals(0L, PlayerLogic.sleepRemainingMs(5_000L, 5_000L))
        assertEquals(0L, PlayerLogic.sleepRemainingMs(5_000L, 9_000L))
    }

    @Test
    fun sleepFadeGain_isLinearInLastTenSeconds() {
        assertEquals(1f, PlayerLogic.sleepFadeGain(10_000L))
        assertEquals(1f, PlayerLogic.sleepFadeGain(60_000L))
        assertEquals(0.5f, PlayerLogic.sleepFadeGain(5_000L), 1e-6f)
        assertEquals(0.1f, PlayerLogic.sleepFadeGain(1_000L), 1e-6f)
        assertEquals(0f, PlayerLogic.sleepFadeGain(0L))
        assertEquals(0f, PlayerLogic.sleepFadeGain(-500L))
        // 自定义窗口
        assertEquals(0.5f, PlayerLogic.sleepFadeGain(1_000L, fadeWindowMs = 2_000L), 1e-6f)
        assertEquals(1f, PlayerLogic.sleepFadeGain(5_000L, fadeWindowMs = 2_000L))
    }

    // ------------------------------------------------------------ 进度 / 跳转

    @Test
    fun seekAndPosition_areClampedAndSanitized() {
        assertEquals(0L, PlayerLogic.clampSeekTarget(-1_000L, 600_000L))
        assertEquals(123_000L, PlayerLogic.clampSeekTarget(123_000L, 600_000L))
        assertEquals(600_000L, PlayerLogic.clampSeekTarget(900_000L, 600_000L))
        // 时长未知（直播 / 尚未就绪）不封顶，只保证非负
        assertEquals(900_000L, PlayerLogic.clampSeekTarget(900_000L, 0L))
        assertEquals(0L, PlayerLogic.clampSeekTarget(-5L, 0L))

        assertEquals(0L, PlayerLogic.sanitizePosition(-10L, 600_000L))
        assertEquals(500L, PlayerLogic.sanitizePosition(500L, 600_000L))
        assertEquals(600_000L, PlayerLogic.sanitizePosition(700_000L, 600_000L))
        assertEquals(700_000L, PlayerLogic.sanitizePosition(700_000L, 0L))
    }

    // ------------------------------------------------------------ 请求头

    @Test
    fun sanitizeHttpHeaders_dropsInvalidAndUserAgent() {
        val cleaned = PlayerLogic.sanitizeHttpHeaders(
            linkedMapOf(
                "Referer" to "https://example.com/player",
                "Cookie" to "a=1; b=2",
                "User-Agent" to "CustomUA/1.0",
                "user-agent" to "DuplicateUA/2.0",
                "" to "orphan",
                "Empty" to "   ",
                "Bad\r\nInjected" to "x",
                "X-Bad-Value" to "line1\r\nX-Evil: 1",
            ),
        )
        assertEquals(mapOf("Referer" to "https://example.com/player", "Cookie" to "a=1; b=2"), cleaned)
    }

    @Test
    fun resolveUserAgent_prefersExplicitHeaderThenAppDefaultThenFallback() {
        assertEquals(
            "CustomUA/1.0",
            PlayerLogic.resolveUserAgent(mapOf("User-Agent" to "CustomUA/1.0"), "AppDefault/2.0"),
        )
        assertEquals(
            "AppDefault/2.0",
            PlayerLogic.resolveUserAgent(mapOf("Referer" to "https://x"), "AppDefault/2.0"),
        )
        assertEquals(
            "AppDefault/2.0",
            PlayerLogic.resolveUserAgent(mapOf("user-agent" to "   "), "AppDefault/2.0"),
        )
        assertEquals(
            PlayerLogic.FALLBACK_USER_AGENT,
            PlayerLogic.resolveUserAgent(emptyMap(), null),
        )
        assertEquals(
            PlayerLogic.FALLBACK_USER_AGENT,
            PlayerLogic.resolveUserAgent(emptyMap(), "  "),
        )
        // 带换行的 UA 视为非法，回退默认值
        assertEquals(
            "AppDefault/2.0",
            PlayerLogic.resolveUserAgent(mapOf("User-Agent" to "bad\r\nua"), "AppDefault/2.0"),
        )
    }

    // ------------------------------------------------------------ 错误文案

    @Test
    fun describePlaybackError_mapsHttpCodes() {
        assertTrue(PlayerLogic.describePlaybackError(null, httpCode = 404).contains("不存在"))
        assertTrue(PlayerLogic.describePlaybackError(null, httpCode = 410).contains("不存在"))
        assertTrue(PlayerLogic.describePlaybackError(null, httpCode = 403).contains("拒绝访问"))
        assertTrue(PlayerLogic.describePlaybackError(null, httpCode = 401).contains("拒绝访问"))
        assertTrue(PlayerLogic.describePlaybackError(null, httpCode = 504).contains("超时"))
        assertTrue(PlayerLogic.describePlaybackError(null, httpCode = 503).contains("服务器"))
        assertTrue(PlayerLogic.describePlaybackError(null, httpCode = 400).contains("400"))
        assertTrue(PlayerLogic.describePlaybackError(null, httpCode = 302).contains("302"))
    }

    @Test
    fun describePlaybackError_mapsMedia3ErrorCodes() {
        assertTrue(
            PlayerLogic.describePlaybackError(null, errorCodeName = "ERROR_CODE_IO_NETWORK_CONNECTION_TIMEOUT")
                .contains("超时"),
        )
        assertTrue(
            PlayerLogic.describePlaybackError(null, errorCodeName = "ERROR_CODE_IO_NETWORK_CONNECTION_FAILED")
                .contains("网络"),
        )
        assertTrue(
            PlayerLogic.describePlaybackError(null, errorCodeName = "ERROR_CODE_PARSING_CONTAINER_MALFORMED")
                .contains("损坏"),
        )
        assertTrue(
            PlayerLogic.describePlaybackError(null, errorCodeName = "ERROR_CODE_PARSING_CONTAINER_UNSUPPORTED")
                .contains("不支持"),
        )
        assertTrue(
            PlayerLogic.describePlaybackError(null, errorCodeName = "ERROR_CODE_DECODING_FAILED")
                .contains("解码"),
        )
    }

    @Test
    fun describePlaybackError_mapsNetworkExceptionsAndFallback() {
        assertTrue(PlayerLogic.describePlaybackError(UnknownHostException("x")).contains("网络"))
        assertTrue(PlayerLogic.describePlaybackError(SocketTimeoutException("x")).contains("超时"))
        assertTrue(PlayerLogic.describePlaybackError(SocketException("Connection reset")).contains("网络"))
        assertTrue(PlayerLogic.describePlaybackError(IOException("unable to resolve host foo")).contains("网络"))
        assertTrue(PlayerLogic.describePlaybackError(IOException("connection timed out")).contains("超时"))
        // 嵌套异常也能识别
        assertTrue(
            PlayerLogic.describePlaybackError(RuntimeException("wrapper", UnknownHostException("inner")))
                .contains("网络"),
        )
        // 无法识别时回退到原始 message，并截断过长文本
        val wrapped = PlayerLogic.describePlaybackError(RuntimeException("weird failure"), fallback = "weird failure")
        assertTrue(wrapped.contains("weird failure"))
        val long = "x".repeat(400)
        val clipped = PlayerLogic.describePlaybackError(null, fallback = long)
        assertTrue(clipped.length < 200)
        assertTrue(clipped.endsWith("…"))
        // 完全没有信息时给通用文案
        assertEquals("播放失败，请稍后重试", PlayerLogic.describePlaybackError(null))
    }
}
