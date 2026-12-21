package com.wangzan101.mika.settings.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.asAndroidBitmap
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.captureToImage
import androidx.compose.ui.test.hasSetTextAction
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onAllNodesWithText
import androidx.compose.ui.test.onLast
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.onRoot
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performTextInput
import androidx.compose.ui.unit.dp
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import com.wangzan101.mika.ChineseUi
import com.wangzan101.mika.channel.ChannelConnectionState
import com.wangzan101.mika.chat.ui.DialogueChoices
import com.wangzan101.mika.chat.ui.DialogueHeader
import com.wangzan101.mika.chat.ui.TaskDialogue
import com.wangzan101.mika.chat.ui.functionSurface
import com.wangzan101.mika.device.DeviceTaskApproval
import com.wangzan101.mika.ui.theme.IYoungTheme
import kotlinx.serialization.json.*
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith

@RunWith(AndroidJUnit4::class)
class FeishuEntryTest {
    @get:Rule(order = Int.MIN_VALUE) val chinese = ChineseUi()
    @get:Rule val compose = createComposeRule()

    @Test
    fun cloudBeforeLocalAndLoginRequired() {
        compose.setContent {
            MessagingChannelsScreen(
                ChannelConnectionState.Off,
                false,
                {},
                ChannelConnectionState.Off,
                false,
                {},
                null,
                {},
                null,
                {},
                {},
            )
        }
        val cloud = compose.onNodeWithText("飞书").assertIsDisplayed()
        val local = compose.onNodeWithText("微信").assertIsDisplayed()
        assertTrue(
            cloud.fetchSemanticsNode().boundsInRoot.top <
                local.fetchSemanticsNode().boundsInRoot.top
        )
        capture("feishu-entry.png")
        cloud.performClick()
        compose.onNodeWithText("请先登录企业账号").assertIsDisplayed()
        compose.onNodeWithTag("harness-account").assertIsDisplayed()
        capture("feishu-login.png")
    }

    private fun capture(name: String) {
        val bitmap = compose.onRoot().captureToImage().asAndroidBitmap()
        val context = InstrumentationRegistry.getInstrumentation().targetContext
        context.openFileOutput(name, 0).use {
            bitmap.compress(android.graphics.Bitmap.CompressFormat.PNG, 100, it)
        }
    }

    @Test
    fun taskAndScheduleActionsAreSeparate() {
        val task = buildJsonObject {
            put("task_id", "task-001")
            put("execution", "succeeded")
            put("version", 3)
            put("text", "汇总本周交付的文件数量")
            put("result", "8")
            putJsonObject("delivery") {
                put("id", "d1")
                put("status", "failed")
                put("can_retry", true)
            }
        }
        val plan = buildJsonObject {
            put("plan_id", "p1")
            put("text", "每周汇总项目进度")
            put("frequency", "weekly")
            put("state", "active")
            put("zone", "Asia/Shanghai")
            put("next_due_at", "2027-01-04T01:00:00Z")
            put("version", 1)
        }
        val calls = mutableListOf<String>()
        compose.setContent {
            Column {
                FeishuTaskRow(task, true, { path, _ -> calls.add(path) }, { _, _ -> })
                ScheduleRow(
                    plan,
                    true,
                    { path, _ -> calls.add(path) },
                    { calls.add("confirm cancellation") },
                )
            }
        }
        compose.onNodeWithText("汇总本周交付的文件数量").performClick()
        compose.onNodeWithText("仅补发结果").assertIsDisplayed().performClick()
        assertEquals(listOf("tasks/task-001/redeliver"), calls)
        compose.onNodeWithText("暂停").performClick()
        assertEquals("plans/p1/pause", calls.last())
        compose.onNodeWithText("取消").performClick()
        assertEquals("confirm cancellation", calls.last())
    }

    @Test
    fun onlyExplicitChatChoicesCanSubmit() {
        assertTrue(TaskDialogue.matches("每天早上九点整理日报"))
        assertTrue(!TaskDialogue.matches("请解释每天九点是什么意思"))
        assertTrue(!TaskDialogue.matches("每天九点开会吗？"))
        assertTrue(!TaskDialogue.matches("飞书任务怎么用"))
        assertTrue(!TaskDialogue.matches("今天九点开会吗"))
        val chat = TaskDialogue()
        val card =
            Json.parseToJsonElement(
                    """{"body":"整理日报","actions":[{"label":"确认计划","style":"primary","token":"signed"},{"label":"改为计划","style":"input","token":"time"}]}"""
                )
                .jsonObject
        compose.setContent { Column { DialogueChoices(chat, card) } }
        capture("dialogue-choices.png")
        compose.onNodeWithText("改为计划").performClick()
        compose.onNode(hasSetTextAction()).performTextInput("09:30")
        assertEquals(null, chat.turn)
        compose.onAllNodesWithText("改为计划").onLast().performClick()
        compose.runOnIdle {
            assertEquals("09:30", chat.turn?.text)
            assertEquals("time", chat.turn?.token)
            chat.close()
        }
        compose.onNodeWithText("确认计划").performClick()
        compose.runOnIdle { assertEquals("signed", chat.turn?.token) }
    }

    @Test
    fun structuredScheduleKeepsOnePrimaryButton() {
        val chat = TaskDialogue()
        val card =
            Json.parseToJsonElement(
                    """{"kind":"plan","title":"定时计划","body":"旧版摘要","schedule":{"task":"整理日报","time":"09:00","repeat":"每天","next":"2026-12-22 09:00","caption":"下次执行 12月22日 · 北京时间","zone":"Asia/Shanghai","place":"云端执行","recipient":"本人飞书私聊","notice":"确认后生效，预览有效期 10 分钟"},"actions":[{"style":"primary","label":"确认计划","token":"activate"},{"style":"danger","label":"取消计划","token":"check"}]}"""
                )
                .jsonObject
        compose.setContent {
            Column(Modifier.padding(16.dp)) {
                DialogueHeader(chat, card)
                DialogueChoices(chat, card)
            }
        }
        for (value in listOf("整理日报", "每天", "09:00", "下次执行 12月22日 · 北京时间", "本人飞书私聊")) compose
            .onNodeWithText(value)
            .assertIsDisplayed()
        compose.onNodeWithText("旧版摘要").assertDoesNotExist()
        compose.onNodeWithText("取消计划").assertDoesNotExist()
        capture("plan-summary.png")
        compose.onNodeWithContentDescription("更多").performClick()
        compose.onNodeWithText("取消计划").performClick()
        compose.runOnIdle { assertEquals("check", chat.turn?.token) }
    }

    @Test
    fun taskStatusAndFileRemainIndependent() {
        val chat = TaskDialogue()
        val card =
            Json.parseToJsonElement(
                    """{"kind":"task","title":"汇总本周交付的文件数量","body":"旧版摘要","id":"t1","panel":{"heading":"汇总本周交付的文件数量","rows":[{"text":"执行成功","symbol":"execution","tone":"success"},{"text":"投递失败","symbol":"destination","tone":"warning"}],"result":"本周共交付 8 份文件。"},"files":[{"file_id":"report","name":"result.txt"}],"actions":[{"label":"仅补发结果","style":"primary","token":"resend"},{"label":"我的任务","style":"normal","token":"tasks"}]}"""
                )
                .jsonObject
        var download = ""
        compose.setContent {
            Column(
                Modifier.padding(12.dp).fillMaxWidth().functionSurface().padding(16.dp),
                verticalArrangement = Arrangement.spacedBy(8.dp),
            ) {
                DialogueHeader(chat, card)
                DialogueChoices(chat, card) { download = it["file_id"]!!.jsonPrimitive.content }
            }
        }
        compose.onNodeWithText("旧版摘要").assertDoesNotExist()
        for (label in listOf("执行成功", "投递失败", "本周共交付 8 份文件。")) compose
            .onNodeWithText(label)
            .assertIsDisplayed()
        capture("card-status.png")
        compose.onNodeWithText("result.txt").performClick()
        compose.runOnIdle {
            assertEquals("report", download)
            assertEquals(null, chat.turn)
        }
        compose.onNodeWithText("仅补发结果").performClick()
        compose.runOnIdle { assertEquals("resend", chat.turn?.token) }
    }

    @Test
    fun deviceApprovalRequiresTap() {
        var decision: Boolean? = null
        compose.setContent { DeviceTaskApproval("测试账号", "测试设备", "整理本周日报", false) { decision = it } }
        compose.onNodeWithText("测试账号 · 测试设备").assertIsDisplayed()
        compose.onNodeWithText("整理本周日报").assertIsDisplayed()
        compose.runOnIdle { assertEquals(null, decision) }
        compose.onNodeWithText("取消").performClick()
        compose.runOnIdle { assertEquals(false, decision) }
    }

    @Test
    fun timeChoicesPreserveSignedSelection() {
        val chat = TaskDialogue()
        val card =
            Json.parseToJsonElement(
                    """{"kind":"choice","title":"你指哪个时间？","body":"旧版摘要","panel":{"heading":"整理日报","rows":[{"symbol":"clock","tone":"neutral","text":"北京时间"}]},"actions":[{"symbol":"clock","label":"09:00","token":"early","style":"normal"},{"symbol":"clock","label":"21:00","token":"late","style":"normal"}]}"""
                )
                .jsonObject
        compose.setContent {
            Column(
                Modifier.padding(12.dp).fillMaxWidth().functionSurface().padding(16.dp),
                verticalArrangement = Arrangement.spacedBy(8.dp),
            ) {
                DialogueHeader(chat, card)
                DialogueChoices(chat, card)
            }
        }
        compose.onNodeWithText("北京时间").assertIsDisplayed()
        val start = compose.onNodeWithText("09:00").fetchSemanticsNode().boundsInRoot
        val end = compose.onNodeWithText("21:00").fetchSemanticsNode().boundsInRoot
        assertTrue(start.right <= end.left || start.bottom <= end.top)
        capture("card-time.png")
        compose.onNodeWithText("21:00").performClick()
        compose.runOnIdle { assertEquals("late", chat.turn?.token) }
    }

    @Test
    fun taskMenuAndListUseOriginalActions() {
        val chat = TaskDialogue()
        val menu =
            Json.parseToJsonElement(
                    """{"kind":"menu","title":"云端任务","body":"在这里创建任务、确认计划，或处理未完成的事项。","actions":[{"symbol":"create","label":"创建任务","token":"new","style":"input"},{"symbol":"calendar","label":"新建计划","token":"schedule","style":"input"},{"symbol":"task","label":"我的任务","token":"list","style":"normal"},{"symbol":"calendar","label":"我的计划","token":"plans","style":"normal"},{"symbol":"warning","label":"需要处理","token":"issues","style":"normal"}]}"""
                )
                .jsonObject
        val list =
            Json.parseToJsonElement(
                    """{"kind":"list","title":"我的任务","body":"选择一项查看详情。","actions":[{"symbol":"task","name":"汇总本周交付的文件数量","label":"投递失败 · 汇总本周交付的文件数量 · 223344","badge":"投递失败","tone":"warning","reference":"2026-12-21 09:00 更新","token":"first","style":"normal"},{"symbol":"task","name":"整理日报","label":"执行中 · 整理日报 · 778899","badge":"执行中","tone":"info","reference":"2026-12-21 08:30 更新","token":"second","style":"normal"}]}"""
                )
                .jsonObject
        chat.card = menu
        compose.setContent {
            Column(
                Modifier.padding(12.dp).fillMaxWidth().functionSurface().padding(16.dp),
                verticalArrangement = Arrangement.spacedBy(8.dp),
            ) {
                DialogueHeader(chat, chat.card)
                DialogueChoices(chat, chat.card!!)
            }
        }
        capture("card-menu.png")
        compose.onNodeWithText("我的任务").performClick()
        compose.runOnIdle {
            assertEquals("list", chat.turn?.token)
            chat.close()
            chat.card = list
        }
        compose.onNodeWithText("投递失败").assertIsDisplayed()
        capture("card-list.png")
        compose.onNodeWithText("整理日报").performClick()
        compose.runOnIdle { assertEquals("second", chat.turn?.token) }
    }

    @Test
    fun narrowDeviceCardAndInputInDarkMode() {
        val chat = TaskDialogue()
        val card =
            Json.parseToJsonElement(
                    """{"kind":"review","title":"确认任务","body":"旧版摘要","panel":{"heading":"汇总本周交付的文件数量","rows":[{"text":"设计工作室的 MacBook Pro · 只显示文本，设备端另行确认","symbol":"device","tone":"info"},{"text":"本人飞书私聊","symbol":"destination","tone":"neutral"}]},"actions":[{"style":"primary","label":"请求设备确认","token":"device-confirm"},{"style":"normal","symbol":"cloud","label":"改为云端","token":"cloud"},{"style":"input","label":"改为计划","symbol":"calendar","token":"input"}]}"""
                )
                .jsonObject
        compose.setContent {
            IYoungTheme(dark = true) {
                Column(
                    Modifier.background(IYoungTheme.colors.bg)
                        .padding(10.dp)
                        .width(280.dp)
                        .functionSurface()
                        .padding(16.dp),
                    verticalArrangement = Arrangement.spacedBy(8.dp),
                ) {
                    DialogueHeader(chat, card)
                    DialogueChoices(chat, card)
                }
            }
        }
        compose.onNodeWithText("请求设备确认").assertIsDisplayed()
        capture("card-device-dark.png")
        compose.onNodeWithText("改为计划").performClick()
        compose.runOnIdle { assertEquals(null, chat.turn) }
        compose.onNodeWithText("取消").performClick()
        compose.onNodeWithText("请求设备确认").performClick()
        compose.runOnIdle { assertEquals("device-confirm", chat.turn?.token) }
    }

    @Test
    fun longResultExpandsWithoutSubmittingAnything() {
        val chat = TaskDialogue()
        val card = buildJsonObject {
            put("kind", "task")
            putJsonObject("panel") {
                put("heading", "周报")
                putJsonArray("rows") {}
                put("result", "第一行\n第二行\n第三行\n第四行\n第五行")
            }
            putJsonArray("actions") {}
        }
        compose.setContent {
            Column(Modifier.width(280.dp).functionSurface().padding(16.dp)) {
                DialogueChoices(chat, card)
            }
        }
        compose.onNodeWithText("展开").performClick()
        compose.onNodeWithText("收起").performClick()
        compose.onNodeWithText("展开").assertIsDisplayed()
        compose.runOnIdle { assertEquals(null, chat.turn) }
    }
}
