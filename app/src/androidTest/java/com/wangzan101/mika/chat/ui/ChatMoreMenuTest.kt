package com.wangzan101.mika.chat.ui

import com.wangzan101.mika.enterprise.ChatSyncMode
import androidx.compose.ui.test.assertCountEquals
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.assertIsDisplayed
import com.wangzan101.mika.R
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onAllNodesWithTag
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.performClick
import com.wangzan101.mika.ui.theme.IYoungTheme
import org.junit.Assert.assertEquals
import org.junit.Rule
import org.junit.Test

class ChatMoreMenuTest {
    @get:Rule val compose = createComposeRule()

    @Test fun enterpriseSyncExplainsDraftPrivacy() = checkSync(ChatSyncMode.Enterprise, R.string.chat_sync_enterprise_notice)

    @Test fun localChatExplainsModelContext() = checkSync(ChatSyncMode.Local, R.string.chat_sync_local_notice)

    private fun checkSync(mode: ChatSyncMode, notice: Int) {
        compose.setContent {
            IYoungTheme { ChatMoreMenu(null, {}, {}, {}, syncMode = { mode }) }
        }
        compose.onNodeWithTag("chat-more").performClick()
        compose.onNodeWithTag("chat-menu-sync").performClick()
        val context = androidx.test.platform.app.InstrumentationRegistry.getInstrumentation().targetContext
        compose.onNodeWithText(context.getString(notice)).assertIsDisplayed()
        compose.onNodeWithText(context.getString(R.string.ok_got_it)).performClick()
    }

    @Test fun exportEntryOpensExportWhenTheConversationHasMessages() {
        var exports = 0
        compose.setContent {
            IYoungTheme { ChatMoreMenu(null, {}, {}, {}, onExport = { exports++ }, bare = true) }
        }
        compose.onNodeWithTag("chat-more").performClick()
        compose.onNodeWithTag("chat-menu-export").performClick()
        compose.waitForIdle()
        assertEquals(1, exports)
    }

    @Test fun noExportEntryForAnEmptyConversation() {
        compose.setContent {
            IYoungTheme { ChatMoreMenu(null, {}, {}, {}, onExport = null, bare = true) }
        }
        compose.onNodeWithTag("chat-more").performClick()
        compose.onNodeWithTag("chat-menu-call-settings").assertExists()
        compose.onNodeWithTag("chat-menu-sync").assertDoesNotExist()
        compose.onAllNodesWithTag("chat-menu-export").assertCountEquals(0)
    }
}
