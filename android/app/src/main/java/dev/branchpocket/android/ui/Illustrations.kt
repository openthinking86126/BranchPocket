package dev.branchpocket.android.ui

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.size
import androidx.compose.material3.Icon
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.rotate
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.unit.dp
import dev.branchpocket.android.ui.theme.Brand

/*
 * Vector illustrations ported from `ios/BranchPocket/Design.swift`. Same shapes, same colours,
 * same offsets — only the drawing API is different (Compose Canvas instead of SwiftUI).
 * They are what keeps the Android app recognisably the same product.
 */

/** Laptop and phone linked by a little commit graph: "your computer, in your pocket". */
@Composable
fun HeroIllustration(modifier: Modifier = Modifier) {
    Canvas(modifier.size(130.dp, 110.dp)) {
        val center = Offset(size.width / 2f, size.height / 2f)
        fun p(x: Float, y: Float) = Offset(center.x + x.dp.toPx(), center.y + y.dp.toPx())
        fun dp(value: Float) = value.dp.toPx()

        // Soft halo behind the devices.
        drawCircle(Color.White.copy(alpha = 0.12f), radius = dp(60f), center = p(6f, 4f))

        // Laptop screen with four code lines.
        val screenCenter = p(-12f, 1f)
        val screenSize = Size(dp(84f), dp(56f))
        drawRoundRect(
            color = Color.White.copy(alpha = 0.95f),
            topLeft = screenCenter - Offset(screenSize.width / 2, screenSize.height / 2),
            size = screenSize,
            cornerRadius = CornerRadius(dp(6f)),
        )
        val lines = listOf(
            28f to Brand.Teal,
            44f to Brand.Indigo.copy(alpha = 0.6f),
            34f to Brand.Coral,
            20f to Brand.Indigo.copy(alpha = 0.35f),
        )
        val totalHeight = dp(4f) * lines.size + dp(5f) * (lines.size - 1)
        var lineY = screenCenter.y - totalHeight / 2
        for ((width, color) in lines) {
            drawCapsule(
                topLeft = Offset(screenCenter.x - screenSize.width / 2 + dp(10f), lineY),
                width = dp(width),
                height = dp(4f),
                color = color,
            )
            lineY += dp(9f)
        }
        drawCapsule(
            topLeft = Offset(screenCenter.x - dp(50f), p(-12f, 33f).y - dp(3f)),
            width = dp(100f),
            height = dp(6f),
            color = Color.White.copy(alpha = 0.8f),
        )

        // Phone, tilted a little.
        val phoneCenter = p(40f, 16f)
        val phoneSize = Size(dp(30f), dp(52f))
        rotate(degrees = 8f, pivot = phoneCenter) {
            drawRoundRect(
                color = Color.Black.copy(alpha = 0.15f),
                topLeft = phoneCenter - Offset(phoneSize.width / 2, phoneSize.height / 2) + Offset(dp(1f), dp(3f)),
                size = phoneSize,
                cornerRadius = CornerRadius(dp(7f)),
            )
            drawRoundRect(
                color = Color.White,
                topLeft = phoneCenter - Offset(phoneSize.width / 2, phoneSize.height / 2),
                size = phoneSize,
                cornerRadius = CornerRadius(dp(7f)),
            )
            drawCircle(Brand.Teal, radius = dp(4f), center = phoneCenter - Offset(0f, dp(8f)))
            drawCapsule(
                topLeft = phoneCenter + Offset(-dp(8f), dp(2f) - dp(2f)),
                width = dp(16f),
                height = dp(4f),
                color = Brand.Indigo.copy(alpha = 0.3f),
            )
            drawCapsule(
                topLeft = phoneCenter + Offset(-dp(6f), dp(11f)),
                width = dp(12f),
                height = dp(4f),
                color = Brand.Coral.copy(alpha = 0.6f),
            )
        }

        // Branch graph above the devices.
        val graphTop = p(7f, -51f)
        val graphBottom = p(53f, -51f)
        val graphMid = p(30f, -21f)
        val graph = Path().apply {
            moveTo(graphTop.x, graphTop.y)
            quadraticBezierTo(graphTop.x, graphMid.y, graphMid.x, graphMid.y)
            moveTo(graphBottom.x, graphBottom.y)
            quadraticBezierTo(graphBottom.x, graphMid.y, graphMid.x, graphMid.y)
        }
        drawPath(
            path = graph,
            color = Color.White.copy(alpha = 0.9f),
            style = Stroke(width = dp(2.5f), cap = StrokeCap.Round),
        )
        drawCircle(Color.White, radius = dp(4.5f), center = graphTop)
        drawCircle(Brand.Sun, radius = dp(4.5f), center = graphBottom)
        drawCircle(Color.White, radius = dp(4.5f), center = graphMid)

        drawSparkle(p(-52f, -34f), dp(6f), Brand.Sun)
        drawSparkle(p(60f, -8f), dp(4f), Color.White.copy(alpha = 0.8f))
    }
}

/** Everything committed and pushed: a tidy box with a check and sparkles. */
@Composable
fun AllCleanIllustration(modifier: Modifier = Modifier) {
    Canvas(modifier.size(110.dp, 100.dp)) {
        val center = Offset(size.width / 2f, size.height / 2f)
        fun p(x: Float, y: Float) = Offset(center.x + x.dp.toPx(), center.y + y.dp.toPx())
        fun dp(value: Float) = value.dp.toPx()

        drawCircle(Brand.Teal.copy(alpha = 0.12f), radius = dp(48f), center = center)

        rotate(degrees = -6f, pivot = center) {
            val side = dp(54f)
            drawRoundRect(
                brush = Brush.verticalGradient(listOf(Color(0xFF41CFBD), Brand.Teal)),
                topLeft = center - Offset(side / 2, side / 2),
                size = Size(side, side),
                cornerRadius = CornerRadius(dp(14f)),
            )
            val check = Path().apply {
                moveTo(center.x - dp(12f), center.y + dp(1f))
                lineTo(center.x - dp(4f), center.y + dp(9f))
                lineTo(center.x + dp(13f), center.y - dp(9f))
            }
            drawPath(
                path = check,
                color = Color.White,
                style = Stroke(width = dp(5.5f), cap = StrokeCap.Round, join = StrokeJoin.Round),
            )
        }

        drawSparkle(p(38f, -30f), dp(8f), Brand.Sun)
        drawSparkle(p(-40f, -18f), dp(5f), Brand.Violet.copy(alpha = 0.7f))
        drawSparkle(p(34f, 34f), dp(4f), Brand.Coral.copy(alpha = 0.7f))
    }
}

/** Connect a computer: laptop, phone and a dashed link between them. */
@Composable
fun ConnectIllustration(modifier: Modifier = Modifier) {
    Canvas(modifier.size(200.dp, 170.dp)) {
        fun p(x: Float, y: Float) = Offset(x.dp.toPx(), y.dp.toPx())
        fun dp(value: Float) = value.dp.toPx()

        drawCircle(Brand.Indigo.copy(alpha = 0.10f), radius = dp(85f), center = p(100f, 85f))

        val link = Path().apply {
            moveTo(p(62f, 92f).x, p(62f, 92f).y)
            quadraticBezierTo(p(100f, 40f).x, p(100f, 40f).y, p(136f, 84f).x, p(136f, 84f).y)
        }
        drawPath(
            path = link,
            color = Brand.Indigo.copy(alpha = 0.5f),
            style = Stroke(
                width = dp(3f),
                cap = StrokeCap.Round,
                pathEffect = PathEffect.dashPathEffect(floatArrayOf(dp(2f), dp(7f))),
            ),
        )

        // Laptop glyph, drawn instead of an SF Symbol.
        val laptop = p(64f, 100f)
        val screen = Size(dp(46f), dp(30f))
        drawRoundRect(
            color = Brand.Indigo,
            topLeft = laptop - Offset(screen.width / 2, screen.height / 2 + dp(2f)),
            size = screen,
            cornerRadius = CornerRadius(dp(4f)),
            style = Stroke(width = dp(3f)),
        )
        drawRoundRect(
            color = Brand.Indigo,
            topLeft = laptop + Offset(-dp(29f), dp(15f)),
            size = Size(dp(58f), dp(4f)),
            cornerRadius = CornerRadius(dp(2f)),
        )

        // Phone glyph.
        val phone = p(150f, 97f)
        drawRoundRect(
            color = Brand.Teal,
            topLeft = phone - Offset(dp(11f), dp(19f)),
            size = Size(dp(22f), dp(38f)),
            cornerRadius = CornerRadius(dp(5f)),
            style = Stroke(width = dp(3f)),
        )
        drawCapsule(
            topLeft = phone + Offset(-dp(4f), dp(13f)),
            width = dp(8f),
            height = dp(2f),
            color = Brand.Teal,
        )

        drawSparkle(p(106f, 41f), dp(8f), Brand.Sun)
    }
}

/** Empty tray with the group's own symbol and a sparkle. */
@Composable
fun EmptyBoxIllustration(icon: ImageVector, color: Color, modifier: Modifier = Modifier) {
    Box(modifier.size(120.dp, 110.dp), contentAlignment = Alignment.Center) {
        Canvas(Modifier.matchParentSize()) {
            drawCircle(color.copy(alpha = 0.10f), radius = 55.dp.toPx(), center = center)
            drawSparkle(
                center + Offset(40.dp.toPx(), -34.dp.toPx()),
                6.dp.toPx(),
                Brand.Sun,
            )
        }
        Icon(icon, contentDescription = null, tint = color, modifier = Modifier.size(46.dp))
    }
}

private fun DrawScope.drawCapsule(topLeft: Offset, width: Float, height: Float, color: Color) {
    drawRoundRect(
        color = color,
        topLeft = topLeft,
        size = Size(width, height),
        cornerRadius = CornerRadius(height / 2),
    )
}

/** Four-pointed star, the little accent used all over the illustrations. */
fun DrawScope.drawSparkle(center: Offset, radius: Float, color: Color) {
    val k = radius * 0.28f
    val path = Path().apply {
        moveTo(center.x, center.y - radius)
        quadraticBezierTo(center.x + k, center.y - k, center.x + radius, center.y)
        quadraticBezierTo(center.x + k, center.y + k, center.x, center.y + radius)
        quadraticBezierTo(center.x - k, center.y + k, center.x - radius, center.y)
        quadraticBezierTo(center.x - k, center.y - k, center.x, center.y - radius)
        close()
    }
    drawPath(path, color)
}
