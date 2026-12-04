package com.chanuk.mathe.ui.theme

import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.ui.graphics.Color

// Bright, high-contrast scheme for a 10-year-old.
val GreenPrimary = Color(0xFF2E7D32)
val GreenContainer = Color(0xFFC8E6C9)
val AmberAccent = Color(0xFFFFB300)
val WrongRed = Color(0xFFC62828)

private val LightColors = lightColorScheme(
    primary = GreenPrimary,
    onPrimary = Color.White,
    primaryContainer = GreenContainer,
    onPrimaryContainer = Color(0xFF1B5E20),
    secondary = AmberAccent,
    onSecondary = Color.Black,
    surface = Color(0xFFFFFDF7),
    background = Color(0xFFFFFDF7),
    error = WrongRed
)

private val DarkColors = darkColorScheme(
    primary = GreenContainer,
    onPrimary = Color(0xFF1B5E20),
    secondary = AmberAccent,
    onSecondary = Color.Black,
    error = Color(0xFFEF9A9A)
)

@Composable
fun MatheprobeTheme(
    darkTheme: Boolean = isSystemInDarkTheme(),
    content: @Composable () -> Unit
) {
    MaterialTheme(
        colorScheme = if (darkTheme) DarkColors else LightColors,
        content = content
    )
}