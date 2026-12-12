package dev.branchpocket.android.ui.theme

import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Shapes
import androidx.compose.material3.Typography
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.ui.unit.dp

private val LightScheme = lightColorScheme(
    primary = Brand.Indigo,
    onPrimary = Color.White,
    primaryContainer = Color(0xFFE4E1FF),
    onPrimaryContainer = Color(0xFF1A0B6B),
    secondary = Color(0xFF6B4FC9),
    onSecondary = Color.White,
    secondaryContainer = Color(0xFFEDE5FF),
    onSecondaryContainer = Color(0xFF24104F),
    tertiary = Color(0xFF0E8C80),
    onTertiary = Color.White,
    tertiaryContainer = Color(0xFFB8F0E9),
    onTertiaryContainer = Color(0xFF00201C),
    error = Color(0xFFB3261E),
    onError = Color.White,
    errorContainer = Color(0xFFF9DEDC),
    onErrorContainer = Color(0xFF410E0B),
    background = Color(0xFFF5F5FA),
    onBackground = Color(0xFF1B1B20),
    surface = Color(0xFFF5F5FA),
    onSurface = Color(0xFF1B1B20),
    surfaceVariant = Color(0xFFE4E2EC),
    onSurfaceVariant = Color(0xFF47464F),
    surfaceTint = Brand.Indigo,
    inverseSurface = Color(0xFF303036),
    inverseOnSurface = Color(0xFFF3F0F7),
    inversePrimary = Color(0xFFC6C1FF),
    surfaceDim = Color(0xFFD9D8E0),
    surfaceBright = Color(0xFFFBF9FF),
    surfaceContainerLowest = Color.White,
    surfaceContainerLow = Color(0xFFFAF9FE),
    surfaceContainer = Color(0xFFF1F0F8),
    surfaceContainerHigh = Color(0xFFEBEAF2),
    surfaceContainerHighest = Color(0xFFE5E4EC),
    outline = Color(0xFF797783),
    outlineVariant = Color(0xFFCAC7D4),
    scrim = Color.Black,
)

private val DarkScheme = darkColorScheme(
    primary = Color(0xFFC5C0FF),
    onPrimary = Color(0xFF2A1C8C),
    primaryContainer = Color(0xFF423BB5),
    onPrimaryContainer = Color(0xFFE5E0FF),
    secondary = Color(0xFFCFC0FF),
    onSecondary = Color(0xFF35186F),
    secondaryContainer = Color(0xFF4C2F8C),
    onSecondaryContainer = Color(0xFFEBDDFF),
    tertiary = Color(0xFF7FDDD1),
    onTertiary = Color(0xFF003731),
    tertiaryContainer = Color(0xFF005048),
    onTertiaryContainer = Color(0xFF9CF2E6),
    error = Color(0xFFFFB4AB),
    onError = Color(0xFF690005),
    errorContainer = Color(0xFF93000A),
    onErrorContainer = Color(0xFFFFDAD6),
    background = Color(0xFF101014),
    onBackground = Color(0xFFE6E4EC),
    surface = Color(0xFF101014),
    onSurface = Color(0xFFE6E4EC),
    surfaceVariant = Color(0xFF2A2A33),
    onSurfaceVariant = Color(0xFFCAC7D4),
    surfaceTint = Color(0xFFC5C0FF),
    inverseSurface = Color(0xFFE6E4EC),
    inverseOnSurface = Color(0xFF303036),
    inversePrimary = Color(0xFF5A54E8),
    surfaceDim = Color(0xFF101014),
    surfaceBright = Color(0xFF36353D),
    surfaceContainerLowest = Color(0xFF0B0B0F),
    surfaceContainerLow = Color(0xFF16161B),
    surfaceContainer = Color(0xFF1B1B21),
    surfaceContainerHigh = Color(0xFF212127),
    surfaceContainerHighest = Color(0xFF2A2A31),
    outline = Color(0xFF928F9C),
    outlineVariant = Color(0xFF47464F),
    scrim = Color.Black,
)

private val BaseTypography = Typography()

private val BranchPocketTypography = BaseTypography.copy(
    headlineMedium = BaseTypography.headlineMedium.copy(fontWeight = FontWeight.Bold),
    headlineSmall = BaseTypography.headlineSmall.copy(fontWeight = FontWeight.Bold),
    titleLarge = BaseTypography.titleLarge.copy(fontWeight = FontWeight.Bold),
    titleMedium = BaseTypography.titleMedium.copy(fontWeight = FontWeight.SemiBold),
    titleSmall = BaseTypography.titleSmall.copy(fontWeight = FontWeight.SemiBold),
    labelLarge = BaseTypography.labelLarge.copy(fontWeight = FontWeight.SemiBold),
)

/** Card corners stay generous like the iOS design, while the rest follows M3's scale. */
private val BranchPocketShapes = Shapes(
    extraSmall = RoundedCornerShape(8.dp),
    small = RoundedCornerShape(10.dp),
    medium = RoundedCornerShape(16.dp),
    large = RoundedCornerShape(22.dp),
    extraLarge = RoundedCornerShape(28.dp),
)

@Composable
fun BranchPocketTheme(
    darkTheme: Boolean = isSystemInDarkTheme(),
    content: @Composable () -> Unit,
) {
    MaterialTheme(
        colorScheme = if (darkTheme) DarkScheme else LightScheme,
        typography = BranchPocketTypography,
        shapes = BranchPocketShapes,
        content = content,
    )
}
