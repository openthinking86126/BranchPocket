package dev.branchpocket.android.ui.theme

import androidx.compose.ui.graphics.Color

/**
 * The project's palette, copied value-for-value from `ios/BranchPocket/Design.swift` so the two
 * apps look like the same product. Only the *layout* rules differ (Material 3 on Android).
 */
object Brand {
    val Indigo = Color(0xFF615CED)
    val Violet = Color(0xFF9966F5)
    val Teal = Color(0xFF29B8A8)
    val Coral = Color(0xFFFF7A66)
    val Sun = Color(0xFFFFC74D)

    /** Hero card gradient: top-leading indigo → bottom-trailing violet. */
    val Hero = listOf(Indigo, Violet)

    private val palette = listOf(
        Indigo, Teal, Coral, Violet,
        Color(0xFFFF9800), Color(0xFFE91E63), Color(0xFF4CAF50),
        Color(0xFF2196F3), Color(0xFF00BCD4), Color(0xFF9C27B0),
    )

    /**
     * Stable, pleasant colour for a repository avatar. FNV-1a spreads similar names
     * ("atlas-home", "atlas-api") across the palette instead of clustering on one hue.
     */
    fun colorFor(name: String): Color {
        var hash = 2_166_136_261u
        for (byte in name.lowercase().encodeToByteArray()) {
            hash = (hash xor byte.toUByte().toUInt()) * 16_777_619u
        }
        return palette[(hash % palette.size.toUInt()).toInt()]
    }
}

/** Neutral tones that M3's role tokens don't cover. */
object Ink {
    val Stale = Color(0xFF8E8B96)
    val StaleDark = Color(0xFF9A97A3)
    val Warning = Color(0xFFF0A02E)
}
