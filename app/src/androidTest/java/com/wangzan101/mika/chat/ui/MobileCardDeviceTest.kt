package com.wangzan101.mika.chat.ui

import com.wangzan101.mika.chat.ConversationStore
import com.wangzan101.mika.core.agent.TaskState
import com.wangzan101.mika.core.agent.Turn
import com.wangzan101.mika.settings.Prerequisites
import com.wangzan101.mika.takeover.Takeover
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.flow.MutableStateFlow
import org.junit.After
import java.util.UUID
import com.wangzan101.mika.core.agent.DeskTurn
import android.graphics.Bitmap
import androidx.activity.ComponentActivity
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.test.*
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import androidx.compose.ui.unit.dp
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import com.wangzan101.mika.ChineseUi
import com.wangzan101.mika.cap.sandbox.SharedFile
import com.wangzan101.mika.ui.theme.IYoungTheme
import java.io.File
import kotlinx.serialization.json.*
import org.junit.Assert.*
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith

@RunWith(AndroidJUnit4::class)
class MobileCardDeviceTest {
    @get:Rule(order = Int.MIN_VALUE) val chinese = ChineseUi()
    @get:Rule val compose = createAndroidComposeRule<ComponentActivity>()
    private val host = InstrumentationRegistry.getInstrumentation()
    private val samples by lazy {
        val json = host.context.assets.open("a2ui/examples.json").bufferedReader().use { it.readText() }
        Json.parseToJsonElement(json).jsonObject
    }
    private fun message(name: String) = "```a2ui\n" + samples.getValue(name).toString() + "\n```"

    private fun capture(name: String) {
        compose.waitForIdle()
        compose.mainClock.advanceTimeBy(400)
        android.os.SystemClock.sleep(300)
        compose.waitForIdle()
        val file = File(host.targetContext.cacheDir, "a2ui-$name.png")
        file.outputStream().use { host.uiAutomation.takeScreenshot().compress(Bitmap.CompressFormat.PNG, 100, it) }
    }

    private val directory = File(host.targetContext.cacheDir, "cards-${UUID.randomUUID()}").apply { mkdirs() }
    private val conversations = ConversationStore(File(directory, "chats"))
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)
    private val started = mutableListOf<String>()
    private val actions = object : TaskActions {
        override fun start(goal: String, conversationId: String) { started += goal }
        override fun cancelIn(conversationId: String) {}
        override fun resumeIn(conversationId: String) {}
        override fun takeOverIn(conversationId: String) {}
        override fun handBackIn(conversationId: String) {}
        override fun finishedMyselfIn(conversationId: String) {}
        override fun skipIn(conversationId: String) {}
        override fun answerIn(conversationId: String, text: String) {}
        override fun approveIn(conversationId: String, key: Int) {}
        override fun declineIn(conversationId: String, key: Int) {}
    }

    @After fun cleanup() {
        scope.cancel()
        directory.deleteRecursively()
    }

    @Test fun realTimelineReplaysDeskAndTaskAndSubmitsOnce() {
        conversations.append("history", Turn("请整理本周的数据", message("report"), "succeeded"))
        conversations.append("history", Turn("帮我约一次产品周会", message("choice"), DeskTurn.STATUS))
        val vm = ChatViewModel(scope, MutableStateFlow(TaskState.Idle), MutableStateFlow(Takeover.Stage.None),
            actions, conversations, sandboxReady = MutableStateFlow(true), io = Dispatchers.Main.immediate)
        compose.runOnUiThread { vm.openConversation("history") }
        val screen = MutableStateFlow<Bitmap?>(null)
        val showing = MutableStateFlow(false)
        compose.setContent {
            IYoungTheme {
                ChatScreen(vm, Prerequisites.Check(emptyList()), screen, showing,
                    reduceMotion = true, onOpenDrawer = {}, openSettings = {})
            }
        }
        compose.waitUntil(10000) { compose.onAllNodesWithTag("a2ui-send").fetchSemanticsNodes().isNotEmpty() }
        compose.onNodeWithTag("a2ui-option-1").performClick()
        compose.onNodeWithTag("a2ui-send").assertIsDisplayed().assertIsEnabled()
        capture("timeline")
        val send = compose.onNodeWithTag("a2ui-send").fetchSemanticsNode().boundsInRoot
        val field = compose.onNodeWithTag("composer-field").fetchSemanticsNode().boundsInRoot
        assertTrue("Card action overlaps composer: $send $field", send.bottom <= field.top)
        compose.onNodeWithTag("a2ui-send").performClick()
        compose.waitUntil(5000) { started.isNotEmpty() }
        compose.runOnIdle { assertEquals(listOf("哪天方便开会？\n✓ 周二下午 2:00"), started) }
    }

    @Test fun fiveNativeCardsAndRecordedDecision() {
        var example by mutableStateOf("choice")
        var answer by mutableStateOf<String?>(null)
        compose.setContent {
            IYoungTheme {
                Column(Modifier.fillMaxSize().background(IYoungTheme.colors.bg).statusBarsPadding()
                    .verticalScroll(rememberScrollState()).padding(18.dp)) {
                    val surface = MobileCards.read(message(example))
                    MobileCardList(surface, interaction = CardInteraction(answer, if (answer == null) { value -> answer = value } else null),
                        hasFiles = example == "delivery")
                    if (example == "delivery") DeliveredFiles(listOf(SharedFile("联调记录.txt", 45)), message(example))
                }
            }
        }
        val submit = compose.onNodeWithTag("a2ui-send")
        submit.assertIsNotEnabled()
        compose.onNodeWithTag("a2ui-option-1").performClick()
        compose.onNodeWithTag("a2ui-option-0").performClick()
        capture("choice")
        submit.performClick()
        compose.runOnIdle { assertEquals("哪天方便开会？\n✓ 周一上午 10:00\n✓ 周二下午 2:00", answer) }
        submit.assertDoesNotExist()
        compose.onNodeWithTag("a2ui-option-0").assertIsOn().assertIsNotEnabled()
        compose.runOnIdle { answer = null; example = "confirm" }
        submit.assertIsNotEnabled()
        compose.onNodeWithTag("a2ui-option-1").performClick()
        capture("confirm")
        submit.performClick()
        compose.runOnIdle { assertEquals("按这个时间起草邀请吗？\n✓ 确认", answer); example = "report" }
        compose.onNodeWithTag("a2ui-Progress").assertIsDisplayed()
        compose.onNodeWithTag("a2ui-Data").assertIsDisplayed()
        capture("report")
        compose.runOnIdle { example = "delivery" }
        compose.onNodeWithTag("a2ui-Delivery").assertIsDisplayed()
        compose.onNodeWithText("联调记录.txt").assertIsDisplayed()
        capture("delivery")
    }
}
