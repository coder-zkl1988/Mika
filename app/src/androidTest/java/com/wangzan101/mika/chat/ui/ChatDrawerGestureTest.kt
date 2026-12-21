package com.wangzan101.mika.chat.ui

import androidx.activity.ComponentActivity
import androidx.activity.BackEventCompat
import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.material3.Button
import androidx.compose.material3.Text
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.mutableStateOf
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.layout.positionInRoot
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.assertIsEnabled
import androidx.compose.ui.test.assertIsFocused
import androidx.compose.ui.test.assertIsNotDisplayed
import androidx.compose.ui.test.assertTextEquals
import androidx.compose.ui.test.click
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import androidx.compose.ui.test.onAllNodesWithTag
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performTextInput
import androidx.compose.ui.test.performTouchInput
import androidx.compose.ui.test.swipe
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import com.wangzan101.mika.ChineseUi
import com.wangzan101.mika.chat.ConversationStore
import com.wangzan101.mika.chat.ConversationSummary
import com.wangzan101.mika.core.agent.TaskState
import com.wangzan101.mika.core.agent.Turn
import com.wangzan101.mika.settings.Prerequisites
import com.wangzan101.mika.takeover.Takeover
import com.wangzan101.mika.ui.theme.IYoungTheme
import com.wangzan101.mika.ui.theme.systemBarsFor
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.flow.MutableStateFlow
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import java.io.File
import java.util.UUID
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import kotlin.math.abs
import com.wangzan101.mika.settings.ui.models.use

/** 通过真实触摸验证推开聊天页、半程取消、横向滚动优先、窄窗口/RTL 和返回层级。 */
@RunWith(AndroidJUnit4::class)
class ChatDrawerGestureTest {
    @get:Rule(order = Int.MIN_VALUE) val chinese = ChineseUi()
    @get:Rule val compose = createAndroidComposeRule<ComponentActivity>()

    private val context = InstrumentationRegistry.getInstrumentation().targetContext
    private val dir = File(context.cacheDir, "drawer-gesture-" + UUID.randomUUID())
    private val store = ConversationStore(dir)
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)
    private val windowWidth = mutableStateOf(360.dp)
    private val dark = mutableStateOf(false)
    private var chatX = 0f
    private var chatWidth = 0
    private var underlyingBacks = 0
    private var scrollPosition: () -> Int = { 0 }

    private val actions = object : TaskActions {
        override fun start(goal: String, conversationId: String) {}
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

    private fun show(
        rtl: Boolean = false, scrollable: Boolean = false, realChat: Boolean = false,
        question: String = "侧拉交互验收", answer: String = "这是一条本地测试对话",
        runId: String? = null,
        readHistory: (() -> List<ConversationSummary>)? = null,
    ) {
        compose.runOnUiThread { compose.activity.systemBarsFor(dark = false) }
        store.append("sample", Turn(question, answer, "succeeded", runId = runId))
        val vm = ChatViewModel(
            scope, MutableStateFlow(TaskState.Idle), MutableStateFlow(Takeover.Stage.None), actions, store,
            io = Dispatchers.Main.immediate,
        )
        if (realChat) compose.runOnUiThread { vm.openConversation("sample") }
        compose.setContent {
            IYoungTheme(dark = dark.value) {
                CompositionLocalProvider(LocalLayoutDirection provides if (rtl) LayoutDirection.Rtl else LayoutDirection.Ltr) {
                    BackHandler { underlyingBacks++ }
                    Box(Modifier.width(windowWidth.value).fillMaxHeight().testTag("drawer-host")) {
                        ChatWithDrawer(
                            vm, Prerequisites.Check(emptyList()), reduceMotion = true,
                            conversations = readHistory ?: { store.list() }, conversationChanges = store.changes,
                            search = if (realChat) store.search else null,
                            onSettings = {},
                        ) { open ->
                            Column(Modifier.fillMaxSize().onGloballyPositioned {
                                chatX = it.positionInRoot().x
                                chatWidth = it.size.width
                            }) {
                                if (realChat) {
                                    ChatScreen(
                                        vm, Prerequisites.Check(emptyList()), MutableStateFlow(null), MutableStateFlow(false),
                                        reduceMotion = true, onOpenDrawer = open, openSettings = {}, onVoiceCall = {},
                                    )
                                } else {
                                    Button(open, Modifier.testTag("open-drawer")) { Text("菜单") }
                                    Text("聊天内容保持原有宽度")
                                }
                                if (scrollable && !realChat) {
                                    val scroll = rememberScrollState(200)
                                    scrollPosition = { scroll.value }
                                    Box(Modifier.width(360.dp).height(180.dp).horizontalScroll(scroll).testTag("wide-code")) {
                                        Text("宽代码 ".repeat(100), Modifier.width(1500.dp).background(IYoungTheme.colors.fill))
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
        compose.waitForIdle()
    }

    @After fun cleanUp() { scope.cancel(); dir.deleteRecursively() }

    private fun back() {
        compose.waitForIdle()
        compose.runOnUiThread { compose.activity.onBackPressedDispatcher.onBackPressed() }
        compose.waitForIdle()
    }

    private fun assertClosed() {
        compose.onNodeWithTag("drawer").assertIsNotDisplayed()
        compose.runOnIdle { assertEquals(0f, chatX, 1f) }
    }

    @Test fun menuPushesTheFullWidthChatAndExposedChatClosesIt() {
        show()
        val originalWidth = chatWidth
        compose.onNodeWithTag("open-drawer").performClick()
        compose.onNodeWithTag("drawer").assertIsDisplayed()
        val drawerWidth = compose.onNodeWithTag("drawer").fetchSemanticsNode().size.width
        compose.runOnIdle {
            assertEquals(drawerWidth.toFloat(), chatX, 1f)
            assertEquals(originalWidth, chatWidth)
            assertEquals("leave about a quarter of chat exposed", originalWidth * 0.74f, drawerWidth.toFloat(), 1f)
        }
        compose.onNodeWithTag("drawer-host").performTouchInput { click(Offset(width - 12f, height / 2f)) }
        assertClosed()
    }

    @Test fun shortSlowDragMovesChatBeforeReleaseThenCancels() {
        show()
        val originalWidth = chatWidth
        compose.onNodeWithTag("drawer-host").performTouchInput {
            down(Offset(width * 0.18f, height * 0.55f))
            moveBy(Offset(width * 0.2f, 0f), delayMillis = 400)
        }
        compose.runOnIdle {
            assertTrue("chat should follow the held finger", chatX > 10f && chatX < originalWidth / 2f)
            assertEquals(originalWidth, chatWidth)
        }
        compose.onNodeWithTag("drawer-host").performTouchInput { advanceEventTime(300); up() }
        assertClosed()
    }

    @Test fun rightSwipeOpensAndLeftSwipeOnExposedChatCloses() {
        show()
        compose.onNodeWithTag("drawer-host").performTouchInput {
            swipe(Offset(width * 0.15f, height * 0.55f), Offset(width * 0.95f, height * 0.55f), 500)
        }
        compose.onNodeWithTag("drawer").assertIsDisplayed()
        compose.runOnIdle { assertTrue(chatX > chatWidth / 2f) }
        compose.onNodeWithTag("drawer-host").performTouchInput {
            swipe(Offset(width * 0.95f, height * 0.55f), Offset(width * 0.15f, height * 0.55f), 500)
        }
        assertClosed()
    }

    /** 停住后再松手以排除惯性,按实际拖出位置验证 40% 分界,并覆盖越过中点的情况。 */
    @Test fun slowReleaseOpensAtFortyPercentAndRemainsMonotonic() {
        show()
        val drawerWidth = compose.onNodeWithTag("drawer").fetchSemanticsNode().size.width
        val slop = android.view.ViewConfiguration.get(context).scaledTouchSlop
        for (fraction in listOf(0.35f, 0.41f, 0.55f, 0.75f)) {
            compose.onNodeWithTag("drawer-host").performTouchInput {
                down(Offset(width * 0.1f, height * 0.55f))
                moveBy(Offset(drawerWidth * fraction + slop, 0f), delayMillis = 500)
            }
            compose.runOnIdle { assertEquals("held fraction $fraction", drawerWidth * fraction, chatX, 2f) }
            compose.onNodeWithTag("drawer-host").performTouchInput { advanceEventTime(350); up() }
            if (fraction < 0.4f) assertClosed() else {
                compose.runOnIdle { assertEquals("released fraction $fraction", drawerWidth.toFloat(), chatX, 1f) }
                compose.onNodeWithTag("drawer-host").performTouchInput { click(Offset(width - 12f, height / 2f)) }
                assertClosed()
            }
        }
    }

    @Test fun quickFlickStillOpensBeforeFortyPercent() {
        show()
        compose.onNodeWithTag("drawer-host").performTouchInput {
            swipe(Offset(width * 0.15f, height * 0.55f), Offset(width * 0.4f, height * 0.55f), 100)
        }
        val drawerWidth = compose.onNodeWithTag("drawer").fetchSemanticsNode().size.width
        compose.runOnIdle { assertEquals(drawerWidth.toFloat(), chatX, 1f) }
    }

    @Test fun veryShortFastFlickDoesNotExpandTheDrawer() {
        show()
        compose.onNodeWithTag("drawer-host").performTouchInput {
            swipe(Offset(width * 0.15f, height * 0.55f), Offset(width * 0.23f, height * 0.55f), 50)
        }
        assertClosed()
    }

    @Test fun fastOpenAndCloseHaveVisibleSettlingFrames() {
        show()
        val drawerWidth = compose.onNodeWithTag("drawer").fetchSemanticsNode().size.width.toFloat()
        compose.mainClock.autoAdvance = false
        try {
            compose.onNodeWithTag("drawer-host").performTouchInput {
                swipe(Offset(width * 0.15f, height * 0.55f), Offset(width * 0.4f, height * 0.55f), 100)
            }
            compose.mainClock.advanceTimeByFrame()
            val firstOpenFrame = chatX
            compose.runOnIdle { assertTrue("flick must not jump to open on its first frame", chatX > 0f && chatX < drawerWidth - 2f) }
            compose.mainClock.advanceTimeBy(80)
            compose.runOnIdle { assertTrue("opening must still be easing after 80ms", chatX > firstOpenFrame && chatX < drawerWidth - 2f) }
            compose.mainClock.advanceTimeBy(300)
            compose.runOnIdle { assertEquals(drawerWidth, chatX, 1f) }

            compose.onNodeWithTag("drawer-host").performTouchInput {
                swipe(Offset(width * 0.95f, height * 0.55f), Offset(width * 0.7f, height * 0.55f), 100)
            }
            compose.mainClock.advanceTimeByFrame()
            val firstCloseFrame = chatX
            compose.runOnIdle { assertTrue("flick must not jump to closed on its first frame", chatX > 2f && chatX < drawerWidth) }
            compose.mainClock.advanceTimeBy(80)
            compose.runOnIdle { assertTrue("closing must still be easing after 80ms", chatX < firstCloseFrame && chatX > 2f) }
            compose.mainClock.advanceTimeBy(300)
            assertClosed()
        } finally {
            compose.mainClock.autoAdvance = true
        }
    }

    @Test fun openingFlickCanBeCaughtAndDraggedWithoutAJump() {
        show()
        val drawerWidth = compose.onNodeWithTag("drawer").fetchSemanticsNode().size.width.toFloat()
        compose.mainClock.autoAdvance = false
        try {
            compose.onNodeWithTag("drawer-host").performTouchInput {
                swipe(Offset(width * 0.15f, height * 0.55f), Offset(width * 0.4f, height * 0.55f), 100)
            }
            compose.mainClock.advanceTimeBy(80)
            compose.waitForIdle()
            val beforeCatch = chatX
            compose.onNodeWithTag("drawer-host").performTouchInput {
                down(Offset(width * 0.95f, height * 0.55f))
                moveBy(Offset(-20f, 0f), delayMillis = 16)
            }
            compose.mainClock.advanceTimeByFrame()
            compose.runOnIdle { assertEquals(beforeCatch - 20f, chatX, 2f) }
            compose.onNodeWithTag("drawer-host").performTouchInput { advanceEventTime(350); up() }
            compose.mainClock.advanceTimeBy(300)
            compose.runOnIdle { assertEquals(drawerWidth, chatX, 1f) }
        } finally {
            compose.mainClock.autoAdvance = true
        }
    }

    @Test fun rtlSlowReleaseAlsoOpensAtFortyPercent() {
        show(rtl = true)
        val drawerWidth = compose.onNodeWithTag("drawer").fetchSemanticsNode().size.width
        val slop = android.view.ViewConfiguration.get(context).scaledTouchSlop
        compose.onNodeWithTag("drawer-host").performTouchInput {
            down(Offset(width * 0.9f, height * 0.55f))
            moveBy(Offset(-(drawerWidth * 0.41f + slop), 0f), delayMillis = 500)
            advanceEventTime(350)
            up()
        }
        compose.runOnIdle { assertEquals(-drawerWidth.toFloat(), chatX, 1f) }
    }

    @Test fun horizontalCodeScrollKeepsTheDrawerClosed() {
        show(scrollable = true)
        compose.onNodeWithTag("wide-code").performTouchInput {
            swipe(Offset(width * 0.2f, height / 2f), Offset(width * 0.7f, height / 2f), 500)
        }
        compose.runOnIdle { assertTrue("code consumes the rightward scroll first", scrollPosition() < 200) }
        assertClosed()
    }

    @Test fun openDrawerAdaptsToNarrowerWindowAndMirrorsInRtl() {
        show(rtl = true)
        compose.onNodeWithTag("open-drawer").performClick()
        val panel = compose.onNodeWithTag("drawer").fetchSemanticsNode().boundsInRoot
        val brand = compose.onNodeWithContentDescription("SoYoung HARNESS").fetchSemanticsNode().boundsInRoot
        assertEquals(22f * context.resources.displayMetrics.density, panel.right - brand.right, 1.5f)
        compose.runOnIdle { windowWidth.value = 240.dp }
        compose.waitForIdle()
        val drawerWidth = compose.onNodeWithTag("drawer").fetchSemanticsNode().size.width
        compose.runOnIdle {
            assertEquals(-drawerWidth.toFloat(), chatX, 1f)
            assertTrue("narrow window must keep a 64dp dismissal target", chatWidth - abs(chatX) >= 64 * context.resources.displayMetrics.density - 1)
        }
        back()
        assertClosed()
    }

    @Test fun backClosesDrawerAndClosedChatPassesBackToItsParent() {
        show()
        compose.onNodeWithTag("open-drawer").performClick()
        back()
        assertClosed()
        compose.runOnIdle { assertEquals(0, underlyingBacks) }
        back()
        assertClosed()
        compose.runOnIdle { assertEquals(1, underlyingBacks) }
    }

    @Test fun edgeBackFollowsProgressCancelsAndCanBeStartedAgain() {
        show()
        compose.onNodeWithTag("open-drawer").performClick()
        compose.waitForIdle()
        val expandedX = chatX
        val dispatcher = compose.activity.onBackPressedDispatcher
        fun event(progress: Float) = BackEventCompat(700f, 700f, progress, BackEventCompat.EDGE_RIGHT)
        compose.runOnUiThread { dispatcher.dispatchOnBackStarted(event(0f)) }
        compose.waitForIdle()
        compose.runOnUiThread { dispatcher.dispatchOnBackProgressed(event(0.15f)) }
        compose.waitForIdle()
        compose.runOnIdle { assertEquals(expandedX * 0.85f, chatX, 1f) }
        compose.runOnUiThread { dispatcher.dispatchOnBackProgressed(event(0.6f)) }
        compose.waitForIdle()
        compose.runOnIdle { assertEquals(expandedX * 0.4f, chatX, 1f) }
        compose.runOnUiThread { dispatcher.dispatchOnBackCancelled() }
        compose.waitForIdle()
        compose.runOnIdle { assertEquals(expandedX, chatX, 1f) }
        compose.runOnUiThread { dispatcher.dispatchOnBackStarted(event(0f)) }
        compose.waitForIdle()
        compose.runOnUiThread { dispatcher.dispatchOnBackProgressed(event(0.4f)) }
        compose.waitForIdle()
        back()
        assertClosed()
        compose.runOnIdle { assertEquals(0, underlyingBacks) }
    }

    @Test fun slowHistoryReadDoesNotBlockTheFirstDrawerMovement() {
        val entered = CountDownLatch(1)
        val release = CountDownLatch(1)
        try {
            show(readHistory = {
                check(android.os.Looper.myLooper() != android.os.Looper.getMainLooper())
                entered.countDown()
                check(release.await(10, TimeUnit.SECONDS))
                store.list()
            })
            assertTrue(entered.await(5, TimeUnit.SECONDS))
            compose.onNodeWithTag("open-drawer").performClick()
            compose.onNodeWithTag("drawer").assertIsDisplayed()
            compose.runOnIdle { assertTrue(chatX > chatWidth / 2f) }
        } finally {
            release.countDown()
        }
        // The initial prefetch and the open drawer both read off-thread. Let the list render
        // the released result before @After removes the sample conversation from disk.
        compose.waitUntil(5_000) {
            compose.onAllNodesWithTag("conversation-row").fetchSemanticsNodes().isNotEmpty()
        }
    }

    @Test fun narrowChatKeepsAllFiveToolbarTargetsSeparate() {
        windowWidth.value = 240.dp
        show(realChat = true)
        val bar = compose.onNodeWithTag("chat-top-bar").fetchSemanticsNode().boundsInRoot
        assertEquals(with(compose.density) { 44.dp.toPx() }, bar.height, 1f)
        val controls = listOf("chat-menu", "chat-new", "chat-usage-title", "chat-call", "chat-more")
        val bounds = controls.map { tag ->
            val rect = compose.onNodeWithTag(tag).assertIsDisplayed().fetchSemanticsNode().boundsInRoot
            val min = with(compose.density) { 44.dp.toPx() } - 1f
            assertTrue("$tag touch bounds: $rect", rect.width >= min && rect.height >= min)
            rect
        }
        assertTrue(bounds.zipWithNext().all { (a, b) -> a.right <= b.left + 1f })
        val host = compose.onNodeWithTag("drawer-host").fetchSemanticsNode().boundsInRoot
        assertEquals(host.center.x, bounds[2].center.x, 1f)
        compose.onNodeWithTag("chat-more").performTouchInput { click(center) }
        compose.onNodeWithTag("chat-menu-tasks").assertIsDisplayed()
    }

    private fun capture(name: String) {
        compose.waitForIdle()
        android.os.SystemClock.sleep(320)
        compose.waitForIdle()
        val bitmap = InstrumentationRegistry.getInstrumentation().uiAutomation.takeScreenshot()
        val shots = File(context.getExternalFilesDir(null), "drawer-review").also { it.mkdirs() }
        File(shots, "$name.png").outputStream().use { bitmap.compress(android.graphics.Bitmap.CompressFormat.PNG, 100, it) }
        bitmap.recycle()
    }

    @Test fun replyReadingActionsUseRealTableAndNeverSendImmediately() {
        show(realChat = true, question = "新氧这份财报，最值得看什么？", answer = """
            先看**收入结构**，再看**利润有没有变成现金**。把两项放在一起看，才知道增长能否持续。

            | 看点 | 核对问题 |
            | --- | --- |
            | 收入结构 | 增长来自平台，还是自营诊所？ |
            | 盈利质量 | 扣除一次性收益，还能赚钱吗？ |
            | 经营现金流 | 账面利润有多少真正收回来了？ |

            时间有限，先对照[净利润和经营现金流](https://example.org/report)。两者走势不一致时，再查应收账款。
        """.trimIndent())
        compose.waitUntil(8_000) { compose.onAllNodesWithTag("reply-checklist").fetchSemanticsNodes().isNotEmpty() }
        compose.onNodeWithTag("reply-sources").assertIsDisplayed()
        val toolbar = compose.onNodeWithTag("reply-copy").fetchSemanticsNode().boundsInRoot
        for (tag in listOf("reply-checklist", "reply-reminder")) {
            val chip = compose.onNodeWithTag(tag).assertIsDisplayed().fetchSemanticsNode().boundsInRoot
            assertTrue("$tag must be above the reply toolbar", chip.bottom <= toolbar.top)
        }
        capture("reading")
        compose.runOnUiThread { dark.value = true; compose.activity.systemBarsFor(dark = true) }
        capture("reading-dark")
        compose.runOnUiThread { dark.value = false; compose.activity.systemBarsFor(dark = false) }
        compose.onNodeWithTag("reply-sources").performClick()
        compose.onNodeWithText("example.org").assertIsDisplayed()
        androidx.test.espresso.Espresso.pressBack()
        compose.onNodeWithTag("reply-bookmark").performClick()
        compose.onNodeWithContentDescription("取消收藏").assertExists()
        compose.onNodeWithTag("reply-bookmark").performClick()
        compose.onNodeWithTag("reply-checklist").performClick()
        compose.onNodeWithTag("reply-check-0").performClick()
        compose.onNodeWithText("1 / 3", substring = true).assertExists()
        capture("checklist")
        compose.onNodeWithTag("reply-check-0").performClick()
        compose.onNodeWithText("关闭").performClick()
        compose.onNodeWithTag("reply-reminder").performClick()
        compose.onNodeWithTag("reply-confirm").assertIsDisplayed()
        capture("reminder")
        compose.onNodeWithText("取消").performClick()
        compose.onNodeWithTag("table-row-2").performTouchInput { click(center) }
        compose.onNodeWithTag("table-quote").assertIsDisplayed()
        capture("row-details")
        compose.onNodeWithTag("table-quote").performClick()
        compose.onNodeWithTag("quote-item-0").assertIsDisplayed()
        compose.onNodeWithTag("composer-field").assertTextEquals("")
        capture("row-quote")
        assertEquals(1, store.turns("sample").size)
    }

    @Test fun longReportEndsWithProcessThenSuggestionsThenIcons() {
        val rows = (1..16).joinToString("\n") { "| 核对项目 $it | 查看第 $it 项的统计口径 |" }
        show(realChat = true, runId = "report-1", question = "整理核对项目", answer =
            "| 项目 | 内容 |\n| --- | --- |\n$rows\n\n请先核对报告期，再比较各项指标。")
        compose.waitUntil(8_000) { compose.onAllNodesWithTag("reply-reminder").fetchSemanticsNodes().isNotEmpty() }
        fun bounds(tag: String) = compose.onNodeWithTag(tag).assertIsDisplayed().fetchSemanticsNode().boundsInRoot
        val details = bounds("s0")
        val toolbar = bounds("reply-copy")
        for (tag in listOf("reply-checklist", "reply-reminder")) {
            val chip = bounds(tag)
            assertTrue(details.bottom <= chip.top && chip.bottom <= toolbar.top)
        }
        assertTrue(toolbar.bottom <= bounds("composer-field").top)
        capture("report-order")
    }

    @Test fun wideTableOpensInFullAndQuotesHiddenColumns() {
        show(realChat = true, answer = "| 指标 | 去年 | 今年 |\n| --- | ---: | ---: |\n| 利润 | 3% | 5% |")
        compose.onNodeWithTag("reply-checklist").assertDoesNotExist()
        compose.onNodeWithTag("reply-sources").assertDoesNotExist()
        compose.onNodeWithTag("table-expand").performClick()
        compose.onNodeWithText("今年").assertIsDisplayed()
        compose.onNodeWithText("5%").assertIsDisplayed()
        androidx.test.espresso.Espresso.pressBack()
        compose.onNodeWithTag("table-row-0").performClick()
        compose.onNodeWithText("5%").assertIsDisplayed()
        compose.onNodeWithTag("table-quote").performClick()
        compose.onNodeWithTag("quote-item-0").assertIsDisplayed()
        assertEquals(1, store.turns("sample").size)
    }

    @Test fun confirmedReviewCanBeUndoneWithoutSending() {
        org.junit.Assume.assumeTrue(context.getSystemService(android.app.NotificationManager::class.java).areNotificationsEnabled())
        val runtime = com.wangzan101.mika.task.TriggerRuntime
        val id = runtime.REVIEW_PREFIX + Exchange("", emptyList(), ExchangeStatus.Done("- [ ] 甲\n- [ ] 乙", null), false).replyKey("sample", 0)
        org.junit.Assume.assumeTrue(runtime.list(context).none { it.id == id })
        try {
            show(realChat = true, answer = "- [ ] 甲\n- [ ] 乙")
            compose.waitUntil(8_000) { compose.onAllNodesWithTag("reply-reminder").fetchSemanticsNodes().isNotEmpty() }
            compose.onNodeWithTag("reply-reminder").performClick()
            assertTrue(runtime.list(context).none { it.id == id })
            compose.onNodeWithTag("reply-confirm").performClick()
            compose.waitUntil(8_000) { runtime.list(context).any { it.id == id && it.reminderText != null } }
            val review = compose.onNodeWithTag("reply-review").assertIsDisplayed().fetchSemanticsNode().boundsInRoot
            val toolbar = compose.onNodeWithTag("reply-copy").fetchSemanticsNode().boundsInRoot
            assertTrue("Saved review and undo must precede the toolbar", review.bottom <= toolbar.top)
            compose.onNodeWithText(context.getString(com.wangzan101.mika.R.string.undo)).performClick()
            compose.waitUntil(8_000) { runtime.list(context).none { it.id == id } }
            assertEquals(1, store.turns("sample").size)
        } finally {
            if (runtime.list(context).any { it.id == id }) runtime.remove(context, id)
        }
    }

    @Test fun realChatRemainsUsableAfterOpeningAndClosingTheDrawer() {
        show(realChat = true)
        capture("01-chat")
        compose.onNodeWithContentDescription("菜单").performClick()
        compose.onNodeWithTag("drawer").assertIsDisplayed()
        compose.onNodeWithTag("drawer-search").assertIsDisplayed()
        compose.onNodeWithTag("drawer-settings").assertIsDisplayed()
        capture("02-sidebar")
        back()
        compose.onNodeWithTag("composer-field").assertIsDisplayed()
        capture("03-returned")
        compose.runOnUiThread { dark.value = true; compose.activity.systemBarsFor(dark = true) }
        compose.onNodeWithContentDescription("菜单").performClick()
        compose.onNodeWithTag("drawer").assertIsDisplayed()
        capture("04-dark-sidebar")
        back()
        val field = compose.onNodeWithTag("composer-field").assertIsDisplayed()
        capture("05-dark-chat")
        field.performTouchInput { click(center) }
        field.assertIsFocused().performTextInput("请整理这次讨论的要点")
        compose.onNodeWithContentDescription("发送").assertIsDisplayed().assertIsEnabled()
        compose.runOnUiThread { dark.value = false; compose.activity.systemBarsFor(dark = false) }
        field.assertIsFocused().assertIsDisplayed().assertTextEquals("请整理这次讨论的要点")
        compose.onNodeWithContentDescription("发送").assertIsDisplayed().assertIsEnabled()
    }
}
