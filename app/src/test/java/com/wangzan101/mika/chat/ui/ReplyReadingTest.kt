package com.wangzan101.mika.chat.ui

import com.wangzan101.mika.ui.MdBlock
import com.wangzan101.mika.ui.MarkdownModel
import com.wangzan101.mika.ui.excerpt
import java.time.ZonedDateTime
import org.junit.Assert.*
import org.junit.Test

import androidx.compose.ui.text.style.TextAlign

class ReplyReadingTest {
    @Test fun fullAndCompactTablesShareColumnAlignment() {
        val table = MarkdownModel.parse("| 说明 | 金额 | 变化 | 排名 |\n| --- | --- | :---: | ---: |\n| 业务 | -2,000.50 | +3% | 第一 |\n| 平台 | 200 | -4% | 第二 |").single() as MdBlock.Table
        assertEquals(listOf(TextAlign.Start, TextAlign.End, TextAlign.Center, TextAlign.End), table.align)
    }

    @Test fun readOnlyLinksAndRowQuotes() {
        val text = "[报告](https://example.com/report) [重复](https://example.com/report) [忽略](file:///tmp/test)\n\n" +
            "| 指标 | 说明 | 结果 |\n|---|---|---|\n| 利润 | | 3% |\n| 收入 | **平台** | 5% |"
        val reading = ReplyReading.from(text)
        assertEquals(mapOf("https://example.com/report" to "报告"), reading.links)
        assertEquals(listOf("利润 · 3%", "收入 · 平台 · 5%"), reading.checks)
        val table = MarkdownModel.parse(text).last() as MdBlock.Table
        assertEquals("指标 · 利润\n结果 · 3%", table.excerpt(0))
        assertTrue(ReplyReading.from("普通问答").checks.isEmpty())
        assertTrue(ReplyReading.from("    [示例](https://example.org)").links.isEmpty())
        assertEquals(listOf("买菜", "做饭"), ReplyReading.from("- [ ] 买菜\n- [ ] 做饭").checks)
    }

    @Test fun futureReviewDatesAreUniqueOnSunday() {
        val now = ZonedDateTime.parse("2026-12-20T23:44:00+08:00")
        val dates = reviewDates(now)
        assertEquals(3, dates.distinct().size)
        assertTrue(dates.all { it > now.toInstant().toEpochMilli() })
        assertEquals(dates.sorted(), dates)
    }

    @Test fun bookmarksAreScopedToTheReplyAndThread() {
        val ex = Exchange("prompt", emptyList(), ExchangeStatus.Done("回答", null), false, runId = "unique")
        assertEquals(ex.replyKey("a", 0), ex.replyKey("a", 5))
        assertNotEquals(ex.replyKey("a", 0), ex.replyKey("b", 0))
        assertNotEquals(ex.replyKey("a", 0), ex.copy(runId = "other").replyKey("a", 0))
    }
}
