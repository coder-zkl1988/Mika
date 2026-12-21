package com.wangzan101.mika.chat.ui

import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.width
import androidx.compose.material3.Button
import androidx.compose.material3.Text
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.assertIsEnabled
import androidx.compose.ui.test.assertIsNotDisplayed
import androidx.compose.ui.test.assertIsOn
import androidx.compose.ui.test.hasAnyAncestor
import androidx.compose.ui.test.hasScrollAction
import androidx.compose.ui.test.hasTestTag
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.longClick
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.click
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performScrollToKey
import androidx.compose.ui.test.performScrollToNode
import androidx.compose.ui.test.performTextInput
import androidx.compose.ui.test.performTouchInput
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.Dp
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
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.flow.MutableStateFlow
import org.junit.After
import org.junit.Before
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import java.io.File
import java.util.UUID

/** 侧栏滚动位置:重开后保持历史位置、首次空到非空停在顶部、切搜索和归档从顶部看且不打乱普通列表位置。 */
@RunWith(AndroidJUnit4::class)
class ChatDrawerScrollTest {
    @get:Rule(order = Int.MIN_VALUE) val chinese = ChineseUi()
    @get:Rule val compose = createComposeRule()

    private val context = InstrumentationRegistry.getInstrumentation().targetContext
    private val dir = File(context.cacheDir, "drawer-scroll-" + UUID.randomUUID())
    private val store = ConversationStore(dir)
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)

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

    // 侧栏功能列表的展开与否、顺序存在本机;别的测试展开过「更多」会把对话挤到下面,这里从默认状态开始
    @Before fun resetDrawerNav() {
        context.getSharedPreferences("drawer_nav", android.content.Context.MODE_PRIVATE).edit().clear().commit()
    }

    @After
    fun cleanUp() {
        scope.cancel()
        dir.deleteRecursively()
    }

    private fun seedConversations(activeCount: Int, archivedCount: Int = 0): List<ConversationSummary> {
        val baseTime = 1_700_000_000_000L
        val active = (1..activeCount).map { i ->
            val id = "c-%02d".format(i)
            val title = "历史对话 %02d".format(i)
            store.append(id, Turn(title, "回复 $i", "succeeded"))
            store.setTitle(id, title)
            ConversationSummary(id = id, title = title, updatedAt = baseTime - i * 60_000L)
        }
        val archived = (1..archivedCount).map { i ->
            val id = "a-%02d".format(i)
            val title = "归档对话 %02d".format(i)
            store.append(id, Turn(title, "归档回复 $i", "succeeded"))
            store.setTitle(id, title)
            store.setArchived(id, true)
            ConversationSummary(
                id = id,
                title = title,
                updatedAt = baseTime - (activeCount + i) * 60_000L,
                archivedAt = baseTime - i * 60_000L,
            )
        }
        return active + archived
    }

    /** The list must end above the pinned footer, so the final entry can be tapped directly. */
    private fun openArchiveEntry() {
        drawerList().performScrollToNode(hasTestTag("drawer-archive"))
        val archive = compose.onNodeWithTag("drawer-archive").performScrollTo()
        val bar = compose.onNodeWithTag("drawer-bottom").fetchSemanticsNode().boundsInRoot
        assertTrue(archive.fetchSemanticsNode().boundsInRoot.bottom <= bar.top + 1f)
        archive.performTouchInput { click() }
    }

    private fun drawerList() = compose.onNode(hasScrollAction() and hasAnyAncestor(hasTestTag("drawer")))

    @Test
    fun reopeningDrawerAfterOpeningOldConversationKeepsScrollPosition() {
        val summaries = seedConversations(activeCount = 30)
        val vm = ChatViewModel(
            scope, MutableStateFlow(TaskState.Idle), MutableStateFlow(Takeover.Stage.None), actions, store,
            io = Dispatchers.Main.immediate,
        )
        var resetKey by mutableIntStateOf(0)
        compose.setContent {
            IYoungTheme {
                Box(Modifier.width(360.dp).height(640.dp)) {
                    ChatWithDrawer(
                        vm, Prerequisites.Check(emptyList()), reduceMotion = true,
                        conversations = { summaries }, conversationChanges = store.changes,
                        conversationTitle = store::title,
                        onSettings = {},
                        onRegularChat = { resetKey++ },
                        resetKey = resetKey,
                    ) { open ->
                        Button(open, Modifier.testTag("open-drawer")) { Text("菜单") }
                    }
                }
            }
        }
        compose.waitForIdle()

        compose.onNodeWithTag("open-drawer").performClick()
        compose.waitUntil(5_000) {
            compose.onAllNodes(hasTestTag("conversation-row") and hasText("历史对话 01")).fetchSemanticsNodes().isNotEmpty()
        }
        drawerList().performScrollToNode(hasText("历史对话 22"))
        compose.onNode(hasTestTag("conversation-row") and hasText("历史对话 22")).assertIsDisplayed()
        compose.onNode(hasTestTag("conversation-row") and hasText("历史对话 01")).assertDoesNotExist()

        compose.onNode(hasTestTag("conversation-row") and hasText("历史对话 22")).performTouchInput { click() }
        compose.waitUntil(5_000) { vm.ui.value.conversationId == "c-22" }
        compose.onNodeWithTag("drawer").assertIsNotDisplayed()

        compose.onNodeWithTag("open-drawer").performClick()
        compose.waitForIdle()
        compose.onNodeWithTag("drawer").assertIsDisplayed()
        compose.onNode(hasTestTag("conversation-row") and hasText("历史对话 22")).assertIsDisplayed()
        compose.onNode(hasTestTag("conversation-row") and hasText("历史对话 01")).assertDoesNotExist()
        assertEquals("c-22", vm.ui.value.conversationId)
    }

    @Test
    fun narrowDrawerKeepsItsIdentityAndUsesRealTouchTargets() {
        compose.setContent {
            IYoungTheme {
                Box(Modifier.width(248.dp).height(550.dp)) {
                    ChatDrawer(
                        Prerequisites.Check(emptyList()), DrawerSections(emptyList(), emptyList()),
                        canSearch = true, onNew = {}, onOpen = {}, onSettings = {},
                    )
                }
            }
        }
        compose.onNodeWithContentDescription("SoYoung HARNESS").assertIsDisplayed()
        val top = compose.onNodeWithTag("drawer-new").fetchSemanticsNode().boundsInRoot
        val bottom = compose.onNodeWithTag("drawer-settings").fetchSemanticsNode().boundsInRoot
        assertEquals(top.center.x, bottom.center.x, 1f)
        val density = context.resources.displayMetrics.density
        for (entry in listOf("browser", "saved-tasks", "plans", "files", "all-features")) {
            val box = compose.onNodeWithTag("drawer-$entry").fetchSemanticsNode().boundsInRoot
            assertTrue("$entry should be at least 48dp high", box.height >= density * 48 - 1f)
        }
        val more = compose.onNodeWithTag("drawer-all-features")
        more.performTouchInput { click() }
        compose.onNodeWithTag("drawer-miniapps").assertIsDisplayed()
        drawerList().performScrollToNode(hasTestTag("drawer-new-project"))
        compose.onNodeWithTag("drawer-new-project").performScrollTo().assertIsDisplayed()
        more.performScrollTo().performTouchInput { click() }
        compose.onNodeWithTag("drawer-miniapps").assertIsNotDisplayed()
    }

    @Test
    fun initialLoadFromEmptyStartsAtTop() = verifyInitialScroll(640.dp)

    @Test
    fun shortWindowStartsAtTopAndCanScrollToTheFirstConversation() = verifyInitialScroll(480.dp)

    private fun verifyInitialScroll(height: Dp) {
        var sections by mutableStateOf(DrawerSections(emptyList(), emptyList()))
        compose.setContent {
            IYoungTheme {
                Box(Modifier.width(320.dp).height(height)) {
                    ChatDrawer(
                        check = Prerequisites.Check(emptyList()),
                        sections = sections,
                        showProjectsSection = false,
                        onNew = {},
                        onSettings = {},
                        onOpen = {},
                    )
                }
            }
        }
        compose.waitForIdle()

        val rows = (1..30).map { i ->
            DrawerConversation(
                id = "c-%02d".format(i),
                title = "历史对话 %02d".format(i),
                subtitle = "",
                running = false,
                current = false,
                enabled = true,
            )
        }
        compose.runOnUiThread { sections = DrawerSections(emptyList(), rows) }
        compose.waitForIdle()
        val list = drawerList().fetchSemanticsNode()
        assertEquals(0f, list.config[SemanticsProperties.VerticalScrollAxisRange].value(), 0.01f)
        compose.onNodeWithTag("drawer-browser").assertIsDisplayed()
        // Five 48dp shortcuts can fill a short window. The first conversation follows immediately.
        if (height == 480.dp) drawerList().performScrollToNode(hasText("历史对话 01"))

        compose.onNode(hasTestTag("conversation-row") and hasText("历史对话 01")).assertIsDisplayed()
        compose.onNode(hasTestTag("conversation-row") and hasText("历史对话 30")).assertDoesNotExist()
    }

    @Test
    fun switchingSearchAndArchiveStartsAtTopAndPreservesNormalScroll() {
        val summaries = seedConversations(activeCount = 30, archivedCount = 15)
        val vm = ChatViewModel(
            scope, MutableStateFlow(TaskState.Idle), MutableStateFlow(Takeover.Stage.None), actions, store,
            io = Dispatchers.Main.immediate,
        )
        compose.setContent {
            IYoungTheme {
                Box(Modifier.width(360.dp).height(640.dp)) {
                    ChatWithDrawer(
                        vm, Prerequisites.Check(emptyList()), reduceMotion = true,
                        conversations = { summaries }, conversationChanges = store.changes,
                        conversationTitle = store::title,
                        search = store.search,
                        onSettings = {},
                        reopen = true,
                    ) { open ->
                        Button(open, Modifier.testTag("open-drawer")) { Text("菜单") }
                    }
                }
            }
        }
        compose.waitUntil(5_000) {
            compose.onAllNodes(hasTestTag("conversation-row") and hasText("历史对话 01")).fetchSemanticsNodes().isNotEmpty()
        }

        // Anchor the row near the top before the keyboard reduces the viewport. Scrolling
        // only until the row first appears can leave it under the keyboard after clearing.
        drawerList().performScrollToKey("c-c-22")
        compose.onNode(hasTestTag("conversation-row") and hasText("历史对话 22")).assertIsDisplayed()
        fun scrollPosition() = drawerList().fetchSemanticsNode().config[SemanticsProperties.VerticalScrollAxisRange].value()
        val originalScroll = scrollPosition()
        val originalHeight = drawerList().fetchSemanticsNode().boundsInRoot.height

        compose.onNodeWithTag("drawer-search").performClick().performTextInput("历史对话")
        compose.waitUntil(5_000) {
            compose.onAllNodes(hasText("搜索结果")).fetchSemanticsNodes().isNotEmpty()
        }
        compose.onNodeWithText("搜索结果").assertIsDisplayed()
        compose.onNodeWithTag("drawer-search-clear").performClick()
        // 清空仍保留焦点。软键盘会遮住原列表底部的第 22 行，先核对滚动位置，退出搜索恢复原高度后再核对可见行。
        compose.onNodeWithText("搜索结果").assertDoesNotExist()
        assertEquals(originalScroll, scrollPosition(), 0.01f)
        compose.onNodeWithTag("drawer-search-cancel").performClick()
        compose.waitUntil(5_000) { drawerList().fetchSemanticsNode().boundsInRoot.height >= originalHeight - 1f }
        compose.onNode(hasTestTag("conversation-row") and hasText("历史对话 22")).assertIsDisplayed()

        // 滚到底部进入归档视图:归档页从顶部开始,退出后普通列表仍留在底部附近
        openArchiveEntry()
        compose.waitForIdle()
        compose.onNodeWithTag("drawer-archive-back").assertIsDisplayed()
        compose.onNode(hasTestTag("conversation-row") and hasText("归档对话 01")).assertIsDisplayed()

        compose.onNodeWithTag("drawer-archive-back").performClick()
        compose.waitForIdle()
        compose.onNodeWithTag("drawer-archive").assertIsDisplayed()
        compose.onNode(hasTestTag("conversation-row") and hasText("历史对话 01")).assertDoesNotExist()
    }

    @Test
    fun searchMultiSelectKeepsHitsAndAppliesActionsToCheckedConversations() {
        val summaries = seedConversations(activeCount = 51, archivedCount = 2)
        val vm = ChatViewModel(
            scope, MutableStateFlow(TaskState.Idle), MutableStateFlow(Takeover.Stage.None), actions, store,
            io = Dispatchers.Main.immediate,
        )
        compose.runOnUiThread { vm.openConversation("c-01") }
        compose.waitUntil(5_000) { vm.ui.value.conversationId == "c-01" }
        compose.setContent {
            IYoungTheme {
                ChatWithDrawer(
                    vm, Prerequisites.Check(emptyList()), reduceMotion = true,
                    conversations = {
                        val stored = store.list(includeArchived = true).associateBy { it.id }
                        summaries.mapNotNull { summary -> stored[summary.id]?.copy(updatedAt = summary.updatedAt) }
                    },
                    conversationChanges = store.changes, conversationTitle = store::title,
                    search = store.search, onSettings = {}, reopen = true,
                ) {}
            }
        }

        fun row(title: String) = compose.onNode(hasTestTag("conversation-row") and hasText(title))
        fun select(title: String) {
            compose.waitUntil(5_000) {
                compose.onAllNodes(hasTestTag("conversation-row") and hasText(title)).fetchSemanticsNodes().isNotEmpty()
            }
            row(title).performTouchInput { longClick() }
            compose.onNodeWithTag("drawer-menu-select").performClick()
        }
        fun assertCount(count: Int) {
            compose.onNode(hasText("已选 $count 条") and hasAnyAncestor(hasTestTag("drawer-select-bar"))).assertIsDisplayed()
        }
        fun archived(id: String) = store.list(includeArchived = true).single { it.id == id }.archivedAt != null

        select("历史对话 02")
        assertCount(1)
        compose.onNodeWithTag("drawer-archive-selected").assertIsEnabled()
        compose.onNodeWithTag("drawer-select-cancel").performClick()

        openArchiveEntry()
        select("归档对话 01")
        assertCount(1)
        compose.onNodeWithTag("drawer-unarchive-selected").assertIsEnabled()
        compose.onNodeWithTag("drawer-select-cancel").performClick()
        compose.onNodeWithTag("drawer-archive-back").performClick()

        compose.onNodeWithTag("drawer-search").performClick().performTextInput("归档对话")
        compose.onNodeWithTag("drawer-search-filter-archived").performClick()
        select("归档对话 01")
        row("归档对话 01").assertIsDisplayed().assertIsOn()
        assertCount(1)
        compose.onNodeWithTag("drawer-select-all").performClick()
        assertCount(2)
        row("归档对话 02").performClick()
        assertCount(1)
        compose.onNodeWithTag("drawer-select-cancel").performClick()
        compose.onNodeWithTag("drawer-search-filter-archived").assertIsDisplayed()
        row("归档对话 01").assertIsDisplayed()

        select("归档对话 01")
        compose.onNodeWithTag("drawer-unarchive-selected").performClick()
        compose.waitUntil(5_000) { !archived("a-01") }
        assertEquals(true, archived("a-02"))
        assertEquals("c-01", vm.ui.value.conversationId)

        compose.onNodeWithTag("drawer-search-clear").performClick()
        compose.onNodeWithTag("drawer-search").performClick().performTextInput("历史对话 51")
        compose.onNodeWithTag("drawer-search-filter-active").performClick()
        select("历史对话 51")
        row("历史对话 51").assertIsDisplayed().assertIsOn()
        assertCount(1)
        compose.onNodeWithTag("drawer-archive-selected").performClick()
        compose.waitUntil(5_000) { archived("c-51") }
        assertEquals(false, archived("c-01"))
        assertEquals("c-01", vm.ui.value.conversationId)
    }
}
