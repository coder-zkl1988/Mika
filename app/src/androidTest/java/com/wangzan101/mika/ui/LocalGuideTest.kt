package com.wangzan101.mika.ui

import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onAllNodesWithText
import androidx.compose.ui.test.onNodeWithTag
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import com.wangzan101.mika.ui.theme.IYoungTheme
import com.wangzan101.mika.voice.FunAsrProtocol
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith

@RunWith(AndroidJUnit4::class)
class LocalGuideTest {
    @get:Rule val compose = createComposeRule()

    @Test fun guidesAndNoticeAreBundled() {
        val assets = InstrumentationRegistry.getInstrumentation().targetContext.assets
        for (path in listOf("docs/cli.md", "docs/cli.en.md", FunAsrProtocol.DEPLOY_GUIDE, "legal/NOTICE")) {
            assertTrue(path, assets.open(path).bufferedReader().use { it.readText() }.isNotBlank())
        }
    }

    @Test fun opensComputerGuideLocally() = opensGuide("docs/cli.md", "电脑端 CLI 与 Agent Skill")

    @Test fun opensVoiceGuideLocally() = opensGuide(FunAsrProtocol.DEPLOY_GUIDE, "千问实时语音识别")

    private fun opensGuide(asset: String, title: String) {
        compose.setContent { IYoungTheme { LocalGuideSheet(asset) {} } }
        compose.waitUntil(15_000) {
            compose.onAllNodesWithText(title, substring = true).fetchSemanticsNodes().isNotEmpty()
        }
        compose.onNodeWithTag("local-guide").assertIsDisplayed()
    }
}
