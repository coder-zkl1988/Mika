@file:OptIn(androidx.compose.material3.ExperimentalMaterial3Api::class)

package com.wangzan101.mika.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.wangzan101.mika.R
import com.wangzan101.mika.ui.components.IYoungButton
import com.wangzan101.mika.ui.components.IYoungSheet
import com.wangzan101.mika.ui.theme.IYoungIcons
import com.wangzan101.mika.ui.theme.IYoungTheme
import com.wangzan101.mika.ui.theme.IYoungType

/** Only finished chat replies provide a quote action. Raw Markdown remains untouched. */
internal val LocalTableQuote = compositionLocalOf<((String) -> Unit)?> { null }

internal fun MdBlock.Table.excerpt(index: Int): String = rows[index].mapIndexedNotNull { col, cell ->
    val value = cell.text.trim().ifEmpty { return@mapIndexedNotNull null }
    val label = header[col].text.trim().ifEmpty { "#${col + 1}" }
    "$label · $value"
}.joinToString("\n")

@Composable
internal fun ReplyTable(table: MdBlock.Table, style: TextStyle, quote: (String) -> Unit) {
    val c = IYoungTheme.colors
    val shape = RoundedCornerShape(15.dp)
    var selected by remember(table) { mutableIntStateOf(-1) }
    var full by remember(table) { mutableStateOf(false) }
    val balanced = remember(table) { table.rows.any { it.first().length > 9 } }
    val stacked = LocalDensity.current.fontScale > 1.35f
    val body = style.copy(fontSize = 14.sp, lineHeight = 22.sp, textAlign = TextAlign.Start)
    val label = body.copy(fontWeight = FontWeight.Medium, color = c.ink)
    Column(Modifier.fillMaxWidth().clip(shape).background(c.bg).border(0.75.dp, c.edge, shape)) {
        if (table.header.size > 2) {
            Row(Modifier.fillMaxWidth().clickable(role = Role.Button) { full = true }.testTag("table-expand").padding(13.dp),
                verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                Text(stringResource(R.string.reply_full), style = IYoungType.Value, color = c.ink)
                Icon(IYoungIcons.Arrow, null, Modifier.size(15.dp), tint = c.ink2)
            }
        }
        @Composable fun cells(row: List<AnnotatedString>, heading: Boolean) {
            val headingStyle = IYoungType.Caption.copy(color = c.ink2, fontWeight = FontWeight.Medium)
            Row(Modifier.fillMaxWidth().padding(start = 12.dp, end = 9.dp, top = if (heading) 8.dp else 13.dp, bottom = if (heading) 8.dp else 13.dp),
                horizontalArrangement = Arrangement.spacedBy(7.dp), verticalAlignment = Alignment.Top) {
                if (stacked) Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(5.dp)) {
                    repeat(2) { col ->
                        Text(table.header[col].text, style = headingStyle)
                        Text(row[col].text, style = body)
                    }
                } else {
                    Text(row[0].text, Modifier.weight(if (balanced) 1f else .36f), style = if (heading) headingStyle else label, textAlign = table.align[0])
                    Text(row[1].text, Modifier.weight(1f), style = if (heading) headingStyle else body,
                        textAlign = table.align[1])
                }
                if (heading) Spacer(Modifier.width(14.dp))
                else Icon(IYoungIcons.Chevron, null, Modifier.width(14.dp).height(22.dp), tint = c.ink3)
            }
        }
        if (!stacked) Box(Modifier.background(c.fill)) { cells(table.header, true) }
        table.rows.forEachIndexed { index, row ->
            Box(Modifier.fillMaxWidth().height(0.5.dp).background(c.hair))
            Box(Modifier.fillMaxWidth().testTag("table-row-$index").clickable(role = Role.Button) { selected = index }) { cells(row, false) }
        }
    }
    if (full) IYoungSheet(onDismissRequest = { full = false }) {
        Column(Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).navigationBarsPadding().padding(16.dp)) {
            Text(stringResource(R.string.reply_full), style = IYoungType.Title, color = c.ink, modifier = Modifier.padding(bottom = 12.dp))
            TableGrid(table, style)
        }
    }
    if (selected in table.rows.indices) IYoungSheet(onDismissRequest = { selected = -1 }) {
        Column(Modifier.fillMaxWidth().navigationBarsPadding().padding(horizontal = 20.dp, vertical = 12.dp)) {
            Text(stringResource(R.string.reply_row), style = IYoungType.Title, color = c.ink)
            SelectionContainer(Modifier.weight(1f, fill = false)) {
                Column(Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).padding(vertical = 16.dp)) {
                    table.rows[selected].forEachIndexed { col, item ->
                        Text(table.header[col].text.ifBlank { "#${col + 1}" }, style = IYoungType.Caption, color = c.ink2)
                        Text(item, Modifier.padding(top = 4.dp, bottom = 14.dp), style = body, color = c.ink)
                    }
                }
            }
            val excerpt = table.excerpt(selected)
            IYoungButton(stringResource(R.string.reply_quote), { selected = -1; quote(excerpt) },
                Modifier.fillMaxWidth().testTag("table-quote"), enabled = excerpt.isNotEmpty())
        }
    }
}
