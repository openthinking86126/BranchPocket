package dev.branchpocket.android.ui

import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import java.time.format.DateTimeFormatter

private val monthDay: DateTimeFormatter = DateTimeFormatter.ofPattern("M 月 d 日")
private val fullDate: DateTimeFormatter = DateTimeFormatter.ofPattern("yyyy 年 M 月 d 日")
private val clock: DateTimeFormatter = DateTimeFormatter.ofPattern("yyyy 年 M 月 d 日 HH:mm")

/**
 * "57 分钟前" — written by hand instead of `DateUtils` so the wording stays Chinese even when the
 * phone's system language is not, matching the rest of the copy in both apps.
 */
fun relativeTime(instant: Instant?, now: Long = System.currentTimeMillis()): String {
    if (instant == null) return ""
    val millis = instant.toEpochMilli()
    val minutes = (now - millis) / 60_000
    val hours = minutes / 60
    val days = hours / 24
    return when {
        minutes < 0 -> "刚刚"
        minutes < 1 -> "刚刚"
        minutes < 60 -> "$minutes 分钟前"
        hours < 24 -> "$hours 小时前"
        days == 1L -> "昨天"
        days < 7 -> "$days 天前"
        else -> {
            val zoned = instant.atZone(ZoneId.systemDefault())
            if (zoned.year == LocalDate.now().year) monthDay.format(zoned) else fullDate.format(zoned)
        }
    }
}

fun absoluteTime(instant: Instant?): String =
    instant?.let { clock.format(it.atZone(ZoneId.systemDefault())) } ?: ""
