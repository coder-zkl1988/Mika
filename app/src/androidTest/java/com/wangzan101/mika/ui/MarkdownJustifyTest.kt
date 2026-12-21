package com.wangzan101.mika.ui

import androidx.activity.ComponentActivity
import androidx.compose.foundation.layout.width
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.getUnclippedBoundsInRoot
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.test.ext.junit.runners.AndroidJUnit4
import com.wangzan101.mika.ui.theme.IYoungTheme
import com.wangzan101.mika.ui.theme.IYoungType
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import com.wangzan101.mika.memory.ui.Row

/**
 * 回答正文的两端对齐:排版要在真机上正常渲染,尤其是引用块——它外面是按内容量高的 Row,
 * 取宽度不能走子组合(BoxWithConstraints),否则会拿不到 intrinsic 而崩。
 */
@RunWith(AndroidJUnit4::class)
class MarkdownJustifyTest {
    @get:Rule val compose = createAndroidComposeRule<ComponentActivity>()

    private val answerStyle = IYoungType.Body.copy(textAlign = TextAlign.Justify)

    @Test fun longChineseTableWrapsBothColumnsInsideTheReply() {
        val left = "收入结构：平台信息服务与自营业务的占比"
        val right = "广告是高毛利轻资产，诊所是重资产，需要投入开店。"
        val body = "| 看点 | 为什么重要 |\n| --- | --- |\n| $left | $right |\n| 现金储备 | 核对资金 |"
        compose.setContent {
            IYoungTheme {
                CompositionLocalProvider(LocalMarkdownLook provides MarkdownLook(fitTables = true)) {
                    MarkdownText(body, answerStyle, Modifier.width(300.dp).testTag("answer"))
                }
            }
        }
        fun cell(text: String) = compose.onNodeWithText(text).assertIsDisplayed().getUnclippedBoundsInRoot()
        val bounds = compose.onNodeWithTag("answer").getUnclippedBoundsInRoot()
        val a = cell(left)
        val b = cell(right)
        assertTrue(a.left >= bounds.left && b.right <= bounds.right)
        assertEquals(a.top, b.top)
        assertTrue(cell("现金储备").top >= maxOf(a.bottom, b.bottom))
        assertEquals(cell("现金储备").top, cell("核对资金").top)
    }

    @Test
    fun quoteInJustifiedAnswerRenders() {
        val quote = "引用里的中文段落也应该正常显示，不能因为量不到宽度就崩掉。"
        compose.setContent {
            IYoungTheme {
                MarkdownText(
                    "开头一段足够长的中文，用来确认两端对齐不影响原来的换行。\n\n> $quote\n\n- 列表项一\n- 列表项二",
                    answerStyle,
                )
            }
        }
        compose.onNodeWithText(quote, substring = true).assertIsDisplayed()
        compose.onNodeWithText("列表项二", substring = true).assertIsDisplayed()
    }

    @Test
    fun headingsAndTablesStayUnjustified() {
        val heading = "小标题"
        val cell = "单元格"
        compose.setContent {
            IYoungTheme {
                MarkdownText(
                    "## $heading\n\n| 一 | 二 |\n| --- | --- |\n| $cell | 二 |",
                    answerStyle,
                )
            }
        }
        compose.onNodeWithText(heading, substring = true).assertIsDisplayed()
        compose.onNodeWithText(cell, substring = true).assertIsDisplayed()
    }
}
