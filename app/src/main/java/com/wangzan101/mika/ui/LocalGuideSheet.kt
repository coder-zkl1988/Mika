package com.wangzan101.mika.ui

import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.produceState
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import com.wangzan101.mika.R
import androidx.compose.ui.unit.dp
import com.wangzan101.mika.ui.components.IYoungSheet
import com.wangzan101.mika.ui.theme.IYoungTheme
import com.wangzan101.mika.ui.theme.IYoungType
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

/** These guides are built into the app. Relative links in the source docs become plain text. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
internal fun LocalGuideSheet(asset: String, onDismiss: () -> Unit) {
    val assets = LocalContext.current.assets
    val readFailed = stringResource(R.string.miniapp_import_why_read_failed)
    val guide by produceState("", asset) {
        value = withContext(Dispatchers.IO) {
            val text = try {
                assets.open(asset).bufferedReader().use { it.readText() }
            } catch (_: java.io.IOException) {
                return@withContext readFailed
            }
            text.replace(Regex("""\[([^\]]+)]\((?!https?://)[^)]*\.md(?:#[^)]*)?\)"""), "$1")
        }
    }
    IYoungSheet(onDismissRequest = onDismiss) {
        MarkdownText(
            guide, IYoungType.Body.copy(color = IYoungTheme.colors.ink),
            Modifier.fillMaxWidth().navigationBarsPadding().verticalScroll(rememberScrollState())
                .padding(horizontal = 16.dp, vertical = 12.dp).testTag("local-guide"),
        )
    }
}
