package com.wangzan101.mika.i18n

import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Test
import java.time.LocalDate
import java.time.LocalTime
import java.time.ZoneOffset
import java.util.Locale

class ClockFormatTest {
    private fun plain(s: String) = s.replace(' ', ' ').replace(' ', ' ')

    @After fun reset() {
        ClockFormat.uses24Hour = { true }
        UiText.source = null
    }

    @Test
    fun shortDatePreservesMonthStyleAndOmitsOnlyTheCurrentYear() {
        val day = LocalDate.of(2026, 3, 17)
        val nextYear = day.plusYears(1)
        UiText.source = ResFileTexts.english
        assertEquals("Mar 17", shortDate(day, day))
        assertEquals("Mar 17, 2026", shortDate(day, nextYear))
        UiText.source = ResFileTexts.chinese
        assertEquals("3 月 17 日", shortDate(day, day))
        assertEquals("2026 年 3 月 17 日", shortDate(day, nextYear))
        UiText.source = ResFileTexts("values-b+ug+Latn", Locale.forLanguageTag("ug-Latn"))
        assertEquals("3-ayning 17-küni", shortDate(day, day))
        assertEquals("2026-yili 3-ayning 17-küni", shortDate(day, nextYear))
    }

    @Test
    fun secondsFollowTheHourCycle() {
        val t = LocalTime.of(21, 30, 5)
        assertEquals("21:30:05", ClockFormat.formatTime(t, use24Hour = true, Locale.US, withSeconds = true))
        assertEquals("9:30:05 PM", plain(ClockFormat.formatTime(t, use24Hour = false, Locale.US, withSeconds = true)))
    }

    /** 界面上的钟点跟系统小时制和界面语言走,不再写死 24 小时制。 */
    @Test
    fun clockUsesSystemHourCycleAndUiLanguage() {
        val at = 21L * 3_600_000 + 30 * 60_000 // 1970-01-01 21:30 UTC
        UiText.source = ResFileTexts.english
        ClockFormat.uses24Hour = { false }
        assertEquals("9:30 PM", plain(ClockFormat.clock(at, ZoneOffset.UTC)))
        UiText.source = ResFileTexts.chinese
        assertEquals("下午9:30", ClockFormat.clock(at, ZoneOffset.UTC))
        ClockFormat.uses24Hour = { true }
        assertEquals("21:30", ClockFormat.clock(at, ZoneOffset.UTC))
    }
}
