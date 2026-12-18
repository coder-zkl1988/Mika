package com.wangzan101.mika.about.ui

import com.wangzan101.mika.ui.components.IYoungWordmark
import androidx.compose.runtime.getValue
import androidx.compose.runtime.setValue
import androidx.compose.foundation.layout.RowScope
import com.wangzan101.mika.ui.components.IYoungSheet
import androidx.compose.ui.res.stringResource
import android.widget.Toast
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import com.wangzan101.mika.R
import com.wangzan101.mika.about.CheckStatus
import com.wangzan101.mika.about.ReleaseInfo
import com.wangzan101.mika.about.UpdateState
import com.wangzan101.mika.ui.components.ButtonKind
import com.wangzan101.mika.ui.components.GroupCard
import com.wangzan101.mika.ui.components.ListRow
import com.wangzan101.mika.ui.components.IYoungSwitch
import com.wangzan101.mika.ui.components.IYoungButton
import com.wangzan101.mika.ui.components.PageScaffold
import com.wangzan101.mika.ui.components.RowChevron
import com.wangzan101.mika.ui.components.RowValue
import com.wangzan101.mika.ui.components.ValueTone
import com.wangzan101.mika.ui.theme.IYoungIcons
import com.wangzan101.mika.ui.theme.IYoungTheme
import com.wangzan101.mika.ui.theme.IYoungType
import com.wangzan101.mika.ui.theme.IYoungShapes
import com.wangzan101.mika.memory.ui.Link
import com.wangzan101.mika.ui.DiagnosticsSheet
import com.wangzan101.mika.ui.MarkdownText

/** 关于页上点开的底部面板。 */
private enum class AboutSheet { Update, Changelog, Diagnostics }

/** 诊断信息只在用户打开预览后生成。仅在构建时配置了发布源时显示更新入口。 */
@Composable
fun AboutScreen(
    versionName: String,
    build: String,
    beta: Boolean,
    update: UpdateState,
    releasePage: String?,
    onCheck: () -> Unit,
    onOpenUrl: (String) -> Unit,
    onOpenLicense: () -> Unit,
    onBack: () -> Unit,
    diagnostics: () -> String = { "" },
    autoUpdate: Boolean = false,
    onAutoUpdate: (Boolean) -> Unit = {},
    mirrorEnabled: Boolean = false,
    mirrorCount: Int = 0,
    onOpenMirrors: () -> Unit = {},
) {
    val c = IYoungTheme.colors
    val context = LocalContext.current
    var sheet by rememberSaveable { mutableStateOf<AboutSheet?>(null) }
    // 点了「检查更新」后等这一轮结果:有新版直接弹出说明,没有就提示一句
    var waitingRound by remember { mutableIntStateOf(-1) }
    LaunchedEffect(update.manualRounds) {
        if (waitingRound >= 0 && update.manualRounds > waitingRound) {
            waitingRound = -1
            when {
                update.update != null -> sheet = AboutSheet.Update
                update.status == CheckStatus.Failed ->
                    Toast.makeText(context, AboutCopy.OFFLINE_TOAST, Toast.LENGTH_SHORT).show()
                else -> Toast.makeText(context, AboutCopy.UP_TO_DATE_TOAST, Toast.LENGTH_SHORT).show()
            }
        }
    }
    PageScaffold(AboutCopy.TITLE, onBack) {
        Hero(versionName, build, beta)

        if (releasePage != null) GroupCard {
            val v = AboutCopy.checkValue(update)
            ListRow(
                IYoungIcons.Refresh, AboutCopy.CHECK, first = true,
                onClick = {
                    if (update.hasUpdate) sheet = AboutSheet.Update
                    else if (update.status != CheckStatus.Checking) {
                        waitingRound = update.manualRounds
                        onCheck()
                    }
                },
            ) {
                TrailingValue(v)
                RowChevron()
            }
            ListRow(
                IYoungIcons.Download,
                stringResource(R.string.about_auto_update),
                stringResource(R.string.about_auto_update_detail),
                onClick = { onAutoUpdate(!autoUpdate) },
            ) {
                IYoungSwitch(autoUpdate, onAutoUpdate, Modifier.testTag("auto-update-switch"))
            }
            ListRow(IYoungIcons.Globe, stringResource(R.string.about_mirror_sources), onClick = onOpenMirrors, modifier = Modifier.testTag("about-mirrors")) {
                RowValue(
                    if (mirrorEnabled && mirrorCount > 0) stringResource(R.string.about_mirror_route_value, mirrorCount)
                    else stringResource(R.string.about_mirror_route_github),
                )
                RowChevron()
            }
            ListRow(IYoungIcons.Lines, AboutCopy.CHANGELOG, onClick = { sheet = AboutSheet.Changelog }) { RowChevron() }
        }
        GroupCard {
            ListRow(
                IYoungIcons.Bug, AboutCopy.DIAGNOSTICS_TITLE, first = true,
                modifier = Modifier.testTag("about-diagnostics"), onClick = { sheet = AboutSheet.Diagnostics },
            ) { RowChevron() }
            ListRow(
                IYoungIcons.Book, AboutCopy.LICENSE_TITLE, onClick = onOpenLicense,
                modifier = Modifier.testTag("about-license"),
            ) { RowChevron() }
        }
        Text(
            AboutCopy.DATA_NOTE, Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 14.dp),
            style = IYoungType.Hint, color = c.ink3, textAlign = TextAlign.Center,
        )
    }

    val close = { sheet = null }
    when (sheet) {
        AboutSheet.Update -> update.update?.let { r ->
            UpdateSheet(r, versionName, beta, onOpenUrl = { close(); onOpenUrl(it) }, onDismiss = close)
        }
        AboutSheet.Changelog -> releasePage?.let { page ->
            ChangelogSheet(update.latest, onOpenAll = { close(); onOpenUrl(page) }, onDismiss = close)
        }
        AboutSheet.Diagnostics -> DiagnosticsSheet(diagnostics, onDismiss = close)
        null -> Unit
    }
}

@Composable
private fun Hero(versionName: String, build: String, beta: Boolean) {
    val c = IYoungTheme.colors
    Column(
        Modifier.fillMaxWidth().padding(top = 14.dp, bottom = 18.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        IYoungWordmark(Modifier.padding(vertical = 10.dp), large = true)
        Text(AboutCopy.TAGLINE, Modifier.padding(top = 4.dp), style = IYoungType.Caption, color = c.ink2, textAlign = TextAlign.Center)
        Row(Modifier.padding(top = 10.dp).testTag("about-version"), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
            Text(AboutCopy.version(versionName), style = IYoungType.Hint, color = c.ink3)
            if (beta) {
                Text(
                    AboutCopy.BETA, Modifier.background(c.fill, IYoungShapes.Tile).padding(horizontal = 7.dp, vertical = 1.dp),
                    style = IYoungType.Hint, fontWeight = FontWeight.SemiBold, color = c.ink2,
                )
            }
            Text("· ${AboutCopy.buildLabel(build)}", style = IYoungType.Hint, color = c.ink3)
        }
    }
}

/** 行尾的值:转圈、红点加文字,或一段普通的值。 */
@Composable
internal fun RowScope.TrailingValue(v: AboutCopy.CheckValue) {
    if (v.spinner) {
        CircularProgressIndicator(Modifier.size(16.dp).testTag("update-spinner"), color = IYoungTheme.colors.accent, strokeWidth = 2.dp)
        return
    }
    if (v.dot) UpdateDot()
    v.text?.let { RowValue(it, if (v.highlight) ValueTone.Link else ValueTone.Plain) }
}

/** 有新版本时的小红点。 */
@Composable
internal fun UpdateDot(modifier: Modifier = Modifier) {
    Box(modifier.size(8.dp).background(IYoungTheme.colors.bad, CircleShape).testTag("update-dot"))
}


// ---------- 底部面板 ----------

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun AboutSheetFrame(title: String, sub: String?, tag: String, onDismiss: () -> Unit, content: @Composable ColumnScope.() -> Unit) {
    val c = IYoungTheme.colors
    IYoungSheet(
        onDismissRequest = onDismiss,
    ) {
        // 面板内容太高(矮屏、大字号)时整体能滚,底下的按钮总够得着
        Column(
            Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).navigationBarsPadding()
                .padding(start = 16.dp, end = 16.dp, bottom = 16.dp).testTag(tag),
        ) {
            Text(title, style = IYoungType.Title, color = c.ink)
            sub?.let { Text(it, Modifier.padding(top = 2.dp), style = IYoungType.Caption, color = c.ink3) }
            content()
        }
    }
}

/** 更新说明(Markdown),浅底、太长时在框里滚。 */
@Composable
private fun NotesBox(notes: String) {
    val c = IYoungTheme.colors
    Box(
        Modifier.padding(top = 12.dp).fillMaxWidth().heightIn(max = 280.dp)
            .background(c.fill, IYoungShapes.Chip).verticalScroll(rememberScrollState()).padding(12.dp),
    ) {
        MarkdownText(notes, IYoungType.Caption.copy(color = c.ink2))
    }
}

@Composable
internal fun UpdateSheet(r: ReleaseInfo, current: String, beta: Boolean, onOpenUrl: (String) -> Unit, onDismiss: () -> Unit) {
    AboutSheetFrame(AboutCopy.updateTitle(r.version), AboutCopy.updateSub(current, beta, r.date), "update-sheet", onDismiss) {
        if (r.notes.isNotBlank()) NotesBox(r.notes)
        if (r.apkUrl != null) UpdateDownloadControls(r)
        else IYoungButton(AboutCopy.UPDATE_DOWNLOAD, { onOpenUrl(r.pageUrl) }, Modifier.fillMaxWidth().padding(top = 14.dp))
        Text(
            AboutCopy.UPDATE_LATER,
            Modifier.fillMaxWidth().padding(top = 8.dp).clip(IYoungShapes.Tile).clickable(onClick = onDismiss).padding(vertical = 10.dp),
            style = IYoungType.Caption, color = IYoungTheme.colors.ink3, textAlign = TextAlign.Center,
        )
    }
}

@Composable
private fun ChangelogSheet(latest: ReleaseInfo?, onOpenAll: () -> Unit, onDismiss: () -> Unit) {
    val c = IYoungTheme.colors
    AboutSheetFrame(AboutCopy.CHANGELOG, null, "changelog-sheet", onDismiss) {
        if (latest == null) {
            Text(AboutCopy.CHANGELOG_EMPTY, Modifier.padding(top = 10.dp), style = IYoungType.Caption, color = c.ink3)
        } else {
            Text(
                latest.version + (latest.date?.let { " · $it" } ?: ""), Modifier.padding(top = 10.dp),
                style = IYoungType.Label, color = c.ink,
            )
            if (latest.notes.isNotBlank()) NotesBox(latest.notes)
        }
        IYoungButton(AboutCopy.CHANGELOG_ALL, onOpenAll, Modifier.fillMaxWidth().padding(top = 14.dp), kind = ButtonKind.Tonal)
    }
}
