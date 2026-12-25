package com.wangzan101.mika.chat.ui

import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.test.ext.junit.runners.AndroidJUnit4
import com.wangzan101.mika.ChineseUi
import com.wangzan101.mika.settings.ModelChoice
import com.wangzan101.mika.ui.theme.IYoungTheme
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith

/** 「＋」菜单中的模型选择面板。 */
@RunWith(AndroidJUnit4::class)
class MainModelChipTest {
    @get:Rule(order = Int.MIN_VALUE) val chinese = ChineseUi()
    @get:Rule val compose = createComposeRule()

    private val model = ModelChoice.Model("cfg-1")
    private val group = ModelChoice.Group("group-1")

    @Test fun sheetPicksDefaultAndCloses() {
        var picked: ModelChoice? = model
        var closed = false
        compose.setContent {
            IYoungTheme {
                MainModelSheet(MainModelUi(available = true, override = model, label = "DeepSeek V3", globalLabel = "DeepSeek V3"),
                    onPick = { picked = it }, onMore = {}, onDismiss = { closed = true })
            }
        }
        compose.onNodeWithText("默认").performClick()
        compose.runOnIdle {
            assertNull(picked)
            assertTrue(closed)
        }
    }

    @Test fun sheetPicksAGroup() {
        var picked: ModelChoice? = null
        compose.setContent {
            IYoungTheme {
                MainModelSheet(MainModelUi(available = true,
                    options = listOf(MainModelOption(group, "主力兜底", group = true, memberCount = 2))),
                    onPick = { picked = it }, onMore = {}, onDismiss = {})
            }
        }
        compose.onNodeWithText("主力兜底").performClick()
        compose.runOnIdle { assertEquals(group, picked) }
    }
}
