package com.wangzan101.mika.chat.ui

import android.graphics.Bitmap
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.toPixelMap
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.test.captureToImage
import androidx.compose.ui.test.click
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performSemanticsAction
import androidx.compose.ui.test.performTouchInput
import androidx.compose.ui.text.TextLayoutResult
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.dp
import androidx.test.ext.junit.runners.AndroidJUnit4
import com.wangzan101.mika.core.frontdesk.DeskStep
import com.wangzan101.mika.core.frontdesk.DeskTaskPhase
import com.wangzan101.mika.ui.components.GlassBar
import com.wangzan101.mika.ui.components.GlassBlurSupported
import com.wangzan101.mika.ui.components.GlassSurface
import com.wangzan101.mika.ui.components.GlassTaskCard
import com.wangzan101.mika.ui.components.PageBackground
import com.wangzan101.mika.ui.components.glassSource
import com.wangzan101.mika.ui.components.rememberGlassBackdrop
import com.wangzan101.mika.ui.theme.IYoungTheme
import com.wangzan101.mika.ui.theme.LocalSkinBackdrop
import com.wangzan101.mika.ui.theme.SkinBackdrop
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith

@RunWith(AndroidJUnit4::class)
class ChatCardsTest {
    @get:Rule val compose = createComposeRule()

    @Test fun onlyToolbarSamplesTheScrollingLayer() {
        // 红色皮肤、蓝色消息层。输入栏和任务卡只应透出皮肤的颜色。
        val bitmap = Bitmap.createBitmap(2, 2, Bitmap.Config.ARGB_8888).apply { eraseColor(android.graphics.Color.RED) }
        val skin = SkinBackdrop(bitmap.asImageBitmap()).apply { scrim = Color.White.copy(alpha = 0.75f) }
        compose.setContent {
            IYoungTheme(dark = false, reduceMotion = true) {
                CompositionLocalProvider(LocalSkinBackdrop provides skin) {
                    val messages = rememberGlassBackdrop()
                    Box(Modifier.width(200.dp).onSizeChanged { skin.pageSize = it }) {
                        Box(Modifier.matchParentSize().glassSource(messages).background(Color.Blue))
                        Column {
                            GlassSurface(Modifier.testTag("toolbar"), messages) { Box(Modifier.size(200.dp, 52.dp)) }
                            GlassTaskCard(Modifier.testTag("task")) { Box(Modifier.height(64.dp)) }
                            GlassBar(Modifier.testTag("input")) {}
                        }
                    }
                }
            }
        }
        fun sample(tag: String): Color {
            val pixels = compose.onNodeWithTag(tag).captureToImage().toPixelMap()
            return pixels[pixels.width / 2, pixels.height / 2]
        }
        val bar = sample("toolbar")
        val task = sample("task")
        val input = sample("input")
        if (GlassBlurSupported) {
            assertTrue("toolbar: $bar", bar.blue > bar.red)
            assertTrue("task: $task", task.red > task.blue)
            assertTrue("input: $input", input.red > input.blue)
        } else {
            listOf(bar, task, input).forEach { assertEquals(Color.White, it) }
        }
    }

    @Test fun taskCardKeepsStepsAndActionsInteractive() {
        val calls = mutableListOf<String>()
        val context = androidx.test.platform.app.InstrumentationRegistry.getInstrumentation().targetContext
        compose.setContent {
            IYoungTheme(dark = true, reduceMotion = true) {
                PageBackground {
                    TaskCard(
                        "task", "sample", "整理附件", DeskTaskPhase.Running, "正在核对", null,
                        startedAt = null, steps = listOf(DeskStep("读取文件", 0L)), reduceMotion = true,
                        onStop = { calls += "stop" }, onDetail = { calls += "details" }, need = null,
                    )
                }
            }
        }
        fun tap(text: String) = compose.onNodeWithText(text).performTouchInput { click(center) }
        compose.onNodeWithText("读取文件").assertDoesNotExist()
        compose.onNodeWithText("正在核对").assertExists()
        tap("整理附件")
        compose.onNodeWithText("读取文件").assertExists()
        tap("整理附件")
        compose.onNodeWithText("读取文件").assertDoesNotExist()
        tap(context.getString(com.wangzan101.mika.R.string.desk_card_detail))
        tap(context.getString(com.wangzan101.mika.R.string.desk_tray_stop))
        compose.runOnIdle { assertEquals(listOf("details", "stop"), calls) }
    }

    @Test fun collapsedTaskKeepsConfirmationVisibleAndTechnicalStepsPrivate() {
        val trace = "已调用 日历 MCP"
        val steps = List(6) { DeskStep("看了日历的第 $it 页", it * 1000L) } + DeskStep(trace, 6000L)
        compose.setContent {
            IYoungTheme(dark = false, reduceMotion = true) {
                TaskCard("task", "calendar", "整理日程", DeskTaskPhase.NeedsYou, null, null,
                    startedAt = 0L, steps = steps, reduceMotion = true, onStop = {}, onDetail = {},
                    need = { androidx.compose.material3.Text("确认发送邀请？") })
            }
        }
        compose.onNodeWithText("确认发送邀请？").assertExists()
        compose.onNodeWithText(trace).assertDoesNotExist()
        compose.onNodeWithText("看了日历的第 5 页").assertDoesNotExist()
        compose.onNodeWithTag("task-toggle").performTouchInput { click(center) }
        compose.onNodeWithText(trace).assertExists()
        compose.onNodeWithText("看了日历的第 5 页").assertExists()
        compose.onNodeWithText("确认发送邀请？").assertExists()
    }

    @Test fun longCardButtonsShareHeightAndRemainClickable() {
        val cancel = "Hủy"
        val approve = "Cho phép tiếp tục tác vụ quan trọng này"
        val calls = mutableListOf<String>()
        compose.setContent {
            val density = LocalDensity.current
            CompositionLocalProvider(LocalDensity provides Density(density.density, fontScale = 1.6f)) {
                IYoungTheme(dark = false, reduceMotion = true) {
                    Box(Modifier.width(240.dp).testTag("narrow-card")) {
                        NeedCard("Xác nhận", "Nội dung", buttons = {
                            CardButton(cancel, onClick = { calls += "cancel" })
                            CardButton(approve, primary = true, onClick = { calls += "approve" })
                        })
                    }
                }
            }
        }

        val cancelButton = compose.onNodeWithText(cancel).fetchSemanticsNode()
        val approveButton = compose.onNodeWithText(approve).fetchSemanticsNode()
        val cancelBounds = cancelButton.boundsInRoot
        val approveBounds = approveButton.boundsInRoot
        val layouts = mutableListOf<TextLayoutResult>()
        compose.onNodeWithText(approve, useUnmergedTree = true)
            .performSemanticsAction(SemanticsActions.GetTextLayoutResult) { it(layouts) }
        val approveLayout = layouts.single()
        assertEquals(2, approveLayout.lineCount)
        assertTrue("long action wraps above 42dp: ${approveBounds.height}", approveBounds.height > with(compose.density) { 42.dp.toPx() })
        assertEquals("actions share measured height", approveBounds.height, cancelBounds.height, 1f)
        val card = compose.onNodeWithTag("narrow-card").fetchSemanticsNode().boundsInRoot
        assertTrue(cancelBounds.left >= card.left && approveBounds.right <= card.right)

        compose.onNodeWithText(cancel).performTouchInput { click(center) }
        compose.onNodeWithText(approve).performTouchInput { click(center) }
        compose.runOnIdle { assertEquals(listOf("cancel", "approve"), calls) }
    }
}
