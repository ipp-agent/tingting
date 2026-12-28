package com.tinghu.tingshu.ui

import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Typography
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.ui.graphics.Color

/** 7 个种子色，对应 Dart 版主题种子。 */
val ThemeSeeds: List<Pair<String, Color>> = listOf(
    "黛紫" to Color(0xFF6750A4),
    "青瓷" to Color(0xFF006A6A),
    "胭脂" to Color(0xFF7D5260),
    "竹青" to Color(0xFF3F683A),
    "琥珀" to Color(0xFF8A5100),
    "湖蓝" to Color(0xFF00658F),
    "绛红" to Color(0xFF984061),
)

@Composable
fun TingshuTheme(themeMode: String, seedIndex: Int, content: @Composable () -> Unit) {
    val dark = when (themeMode) {
        "dark" -> true
        "light" -> false
        else -> isSystemInDarkTheme()
    }
    val seed = ThemeSeeds.getOrElse(seedIndex) { ThemeSeeds[0] }.second
    val scheme = if (dark) {
        darkColorScheme(
            primary = seed.copy(alpha = 1f).lightenForDark(),
            onPrimary = Color(0xFF1A1024),
            primaryContainer = seed.darken(),
            onPrimaryContainer = Color(0xFFEADDFF),
            secondary = seed.lightenForDark(),
            background = Color(0xFF141218),
            surface = Color(0xFF141218),
            surfaceVariant = Color(0xFF49454F),
        )
    } else {
        lightColorScheme(
            primary = seed,
            onPrimary = Color.White,
            primaryContainer = seed.copy(alpha = 0.14f).compositeOverWhite(),
            onPrimaryContainer = seed.darken(),
            secondary = seed,
            secondaryContainer = seed.copy(alpha = 0.12f).compositeOverWhite(),
            onSecondaryContainer = seed.darken(),
        )
    }
    MaterialTheme(colorScheme = scheme, typography = Typography(), content = content)
}

private fun Color.compositeOverWhite(): Color {
    val a = alpha
    return Color(
        red = red * a + (1 - a),
        green = green * a + (1 - a),
        blue = blue * a + (1 - a),
        alpha = 1f,
    )
}

private fun Color.darken(factor: Float = 0.55f): Color =
    Color(red = red * factor, green = green * factor, blue = blue * factor, alpha = 1f)

private fun Color.lightenForDark(factor: Float = 1.55f): Color =
    Color(
        red = (red * factor).coerceIn(0f, 1f),
        green = (green * factor).coerceIn(0f, 1f),
        blue = (blue * factor).coerceIn(0f, 1f),
        alpha = 1f,
    )
