package com.wangzan101.mika.enterprise

import android.widget.Toast
import androidx.activity.compose.BackHandler
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.background
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.itemsIndexed
import com.wangzan101.mika.chat.ui.MobileCards
import com.wangzan101.mika.chat.ui.MobileCardList
import com.wangzan101.mika.chat.ui.CardInteraction
import com.wangzan101.mika.chat.ui.MobileCardView
import com.wangzan101.mika.chat.ui.MobileCard
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.wangzan101.mika.IYoungApp
import com.wangzan101.mika.R
import com.wangzan101.mika.chat.ui.AttachFiles
import com.wangzan101.mika.chat.ui.NavEntry
import com.wangzan101.mika.chat.ui.SentQuote
import com.wangzan101.mika.core.agent.AttachmentLines
import com.wangzan101.mika.core.agent.QuoteMessage
import com.wangzan101.mika.ui.components.*
import com.wangzan101.mika.ui.theme.*
import java.text.DateFormat
import java.util.Date
import kotlinx.coroutines.*

@Composable
internal fun HistoryEntry(drawer: Boolean = false) {
    val app = LocalContext.current.applicationContext as? IYoungApp ?: return
    val login by app.harness.state.collectAsState()
    val id = login.identity ?: return
    val sync = app.history
    val state by sync.state.collectAsState()
    if (state.owner != id) return
    var opened by rememberSaveable(id.sessionId) { mutableStateOf(false) }
    val label = stringResource(R.string.harness_history)
    if (drawer) {
        Column(Modifier.padding(horizontal = 12.dp)) {
            NavEntry(IYoungIcons.Cloud, label, Modifier.fillMaxWidth().testTag("history-drawer"),
                dot = state.pending > 0, onClick = { opened = true })
        }
    } else {
        GroupCard {
            ListRow(IYoungIcons.Cloud, label, first = true, onClick = { opened = true },
                modifier = Modifier.testTag("history-open")) {
                RowValue(state.rows.size.toString())
                RowChevron()
            }
        }
    }
    if (opened) key(id.sessionId) { HistorySheet(sync, state, id) { opened = false } }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun HistorySheet(sync: PhoneHistory, state: HistoryState, owner: HarnessIdentity, dismiss: () -> Unit) {
    var choosing by rememberSaveable { mutableStateOf(false) }
    var selected by rememberSaveable { mutableStateOf<String?>(null) }
    var confirm by remember { mutableStateOf<LocalChat?>(null) }
    var deleting by remember { mutableStateOf<HistorySummary?>(null) }
    val scope = rememberCoroutineScope()
    val c = IYoungTheme.colors
    val metadata by sync.workspace.collectAsState()
    val workspace = metadata.takeIf { it.owner == owner } ?: WorkspaceState(owner)
    var archived by rememberSaveable { mutableStateOf(false) }
    val current = state.rows.find { it.id == selected }
    LaunchedEffect(current, selected) { if (current == null) selected = null }
    fun back() {
        if (selected != null || choosing) { selected = null; choosing = false }
        else dismiss()
    }
    LaunchedEffect(Unit) { sync.refresh() }
    IYoungSheet(onDismissRequest = dismiss) {
        BackHandler(enabled = choosing || selected != null) { back() }
        Column(Modifier.fillMaxWidth().fillMaxHeight(0.90f).padding(horizontal = 16.dp)) {
            Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                IconButton({ back() }) {
                    Icon(if (choosing || current != null) IYoungIcons.Back else IYoungIcons.Close,
                        stringResource(R.string.back), Modifier.size(21.dp))
                }
                Text(current?.title ?: stringResource(if (choosing) R.string.harness_choose else R.string.harness_history),
                    Modifier.weight(1f), style = IYoungType.Title, color = c.ink, maxLines = 1, overflow = TextOverflow.Ellipsis)
                if (state.working) CircularProgressIndicator(Modifier.padding(14.dp).size(18.dp), color = c.ink, strokeWidth = 2.dp)
                else IconButton({ sync.refresh() }, Modifier.testTag("history-refresh")) {
                    Icon(IYoungIcons.Refresh, stringResource(R.string.refresh), Modifier.size(20.dp))
                }
            }
            Text("${owner.tenant} · ${owner.name}", Modifier.padding(start = 12.dp, bottom = 8.dp), style = IYoungType.Caption, color = c.ink2)
            if (state.issue != null || state.pending > 0) {
                Text(stringResource(when {
                    state.removing -> R.string.harness_deleting
                    state.issue == HarnessIssue.Disabled -> R.string.harness_history_disabled
                    state.issue == HarnessIssue.Offline -> R.string.harness_offline
                    state.issue == null -> R.string.harness_pending
                    else -> R.string.harness_sync_error
                }), Modifier.padding(horizontal = 12.dp, vertical = 6.dp), style = IYoungType.Caption, color = c.warn)
            }
            workspace.issue?.let { issue ->
                Text(stringResource(if (issue == HarnessIssue.Disabled) R.string.harness_workspace_disabled else R.string.harness_workspace_error),
                    Modifier.padding(horizontal = 12.dp, vertical = 6.dp).testTag("workspace-warning"), style = IYoungType.Caption, color = c.warn)
            }
            when {
                current != null -> key(current.id) { Transcript(sync, owner, current, state.revision) }
                choosing -> {
                    val local by produceState<List<LocalChat>?>(null, owner, state.rows) { value = sync.localChats(owner) }
                    LazyColumn {
                        item { FooterNote(stringResource(R.string.harness_select_notice)) }
                        if (local?.isEmpty() == true) item { FooterNote(stringResource(R.string.drawer_project_empty)) }
                        items(local.orEmpty(), key = { it.id }) { chat ->
                            ListRow(IYoungIcons.Chats, chat.title, onClick = { scope.launch { confirm = sync.preview(chat) } },
                                titleMaxLines = 2, modifier = Modifier.testTag("history-local-${chat.id}")) {
                                Icon(IYoungIcons.Plus, null, Modifier.size(18.dp), tint = c.ink2)
                            }
                        }
                    }
                }
                else -> {
                    IYoungButton(stringResource(R.string.harness_choose), { choosing = true },
                        Modifier.fillMaxWidth().padding(vertical = 10.dp).testTag("history-choose"), kind = ButtonKind.Tonal)
                    val rows = state.rows.filter { (workspace.rows[it.id]?.archived == true) == archived }
                        .sortedByDescending { workspace.rows[it.id]?.pinned == true }
                    if (archived || state.rows.any { workspace.rows[it.id]?.archived == true }) {
                        TextButton({ archived = !archived }) {
                            Text(stringResource(if (archived) R.string.drawer_recent else R.string.drawer_archived))
                        }
                    }
                    if (rows.isEmpty() && !state.working) FooterNote(stringResource(if (archived) R.string.drawer_archive_empty else R.string.harness_empty))
                    LazyColumn {
                        items(rows, key = { it.id }) { row ->
                            val date = DateFormat.getDateTimeInstance(DateFormat.SHORT, DateFormat.SHORT).format(Date(row.updated))
                            val info = workspace.rows[row.id] ?: WorkspaceThread(row.id, false, false)
                            val subtitle = listOfNotNull(workspace.projects[info.projectID],
                                if (row.pending) stringResource(R.string.harness_pending) else date).joinToString(" · ")
                            ListRow(if (info.pinned) IYoungIcons.Pin else IYoungIcons.Chats, row.title, subtitle,
                                titleMaxLines = 2, onClick = { selected = row.id }, modifier = Modifier.testTag("history-row-${row.id}")) {
                                ThreadMenu(info, workspace.projects) { sync.editMetadata(owner, row.id, it) }
                                IconButton({ deleting = row }) {
                                    Icon(IYoungIcons.Trash, stringResource(R.string.harness_remove), Modifier.size(18.dp), tint = c.ink3)
                                }
                            }
                        }
                    }
                }
            }
        }
    }
    confirm?.let { chat ->
        IYoungDialog(onDismissRequest = { confirm = null },
            title = { Text(chat.title) },
            text = {
                Text(stringResource(R.string.harness_select_notice) +
                    if (chat.originals.isEmpty()) "" else "\n\n" + chat.originals.joinToString("\n") { it.substringAfterLast('/') },
                    Modifier.heightIn(max = 320.dp).verticalScroll(rememberScrollState()))
            },
            confirmButton = { TextButton({ sync.include(owner, chat); confirm = null; choosing = false }) { Text(stringResource(R.string.harness_sync)) } },
            dismissButton = { TextButton({ confirm = null }) { Text(stringResource(R.string.cancel)) } },
        )
    }
    deleting?.let { row ->
        IYoungDialog(onDismissRequest = { deleting = null }, title = { Text(stringResource(R.string.harness_remove)) },
            text = { Text("${row.title}\n\n" + stringResource(R.string.harness_remove_notice)) },
            confirmButton = { TextButton({ sync.remove(owner, row.id); deleting = null }) {
                Text(stringResource(R.string.harness_remove), color = c.bad)
            } },
            dismissButton = { TextButton({ deleting = null }) { Text(stringResource(R.string.cancel)) } },
        )
    }
}

@Composable
private fun ThreadMenu(info: WorkspaceThread, projects: Map<String, String>, edit: ((WorkspaceThread) -> WorkspaceThread) -> Unit) {
    var open by remember { mutableStateOf(false) }
    var choosingProject by remember { mutableStateOf(false) }
    Box {
        IconButton({ open = true }, Modifier.testTag("history-options-${info.id}")) {
            Icon(IYoungIcons.More, stringResource(R.string.drawer_actions), Modifier.size(18.dp), tint = IYoungTheme.colors.ink2)
        }
        DropdownMenu(expanded = open, onDismissRequest = { open = false }) {
            DropdownMenuItem(text = { Text(stringResource(if (info.pinned) R.string.unpin else R.string.pin)) },
                onClick = { open = false; edit { it.copy(pinned = !it.pinned) } })
            DropdownMenuItem(text = { Text(stringResource(if (info.archived) R.string.drawer_unarchive else R.string.drawer_archive)) },
                onClick = { open = false; edit { it.copy(archived = !it.archived) } })
            if (projects.isNotEmpty()) DropdownMenuItem(text = { Text(stringResource(R.string.drawer_projects)) },
                onClick = { open = false; choosingProject = true })
        }
    }
    if (choosingProject) IYoungDialog(onDismissRequest = { choosingProject = false },
        title = { Text(stringResource(R.string.drawer_projects)) },
        text = {
            LazyColumn(Modifier.heightIn(max = 320.dp)) {
                items(projects.keys.toList(), key = { it }) { id ->
                    DropdownMenuItem(text = { Text(projects.getValue(id)) }, onClick = {
                        choosingProject = false
                        edit { it.copy(projectID = id) }
                    })
                }
            }
        },
        confirmButton = { TextButton({ choosingProject = false }) { Text(stringResource(R.string.cancel)) } },
        dismissButton = { TextButton({ choosingProject = false; edit { it.copy(projectID = null) } }) {
            Text(stringResource(R.string.drawer_select_none))
        } },
    )
}

@Composable
private fun Transcript(sync: PhoneHistory, owner: HarnessIdentity, row: HistorySummary, revision: Long) {
    val item by produceState<HistoryThread?>(null, row, revision) { value = sync.read(owner, row.id) }
    val c = IYoungTheme.colors.forChat()
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    val message = stringResource(R.string.harness_file_error)
    var saving by rememberSaveable { mutableStateOf<String?>(null) }
    var preparing by remember { mutableStateOf(false) }
    fun failed() = Toast.makeText(context, message, Toast.LENGTH_LONG).show()
    val export = rememberLauncherForActivityResult(ActivityResultContracts.CreateDocument("application/octet-stream")) { uri ->
        val ref = item?.attachments()?.firstOrNull { it.sha256 == saving }
        saving = null
        if (uri != null && ref != null) scope.launch {
            val source = sync.original(owner, row.id, ref) ?: return@launch failed()
            try {
                withContext(Dispatchers.IO) {
                    val stream = context.contentResolver.openOutputStream(uri) ?: error("No destination")
                    stream.use { out -> source.inputStream().use { it.copyTo(out) } }
                }
            } catch (e: Exception) { if (e is CancellationException) throw e else failed() }
        }
    }
    LazyColumn(verticalArrangement = Arrangement.spacedBy(14.dp), contentPadding = PaddingValues(vertical = 12.dp)) {
        if (item?.messages?.any { it.files.isNotEmpty() } == true) {
            item { FooterNote(stringResource(R.string.harness_download_help)) }
        }
        val lines = item?.messages.orEmpty()
        itemsIndexed(lines) { index, line ->
            val sent = line.role == "user"
            Column(Modifier.fillMaxWidth(), horizontalAlignment = if (sent) Alignment.End else Alignment.Start) {
                val surface = remember(line) { if (!sent) MobileCards.read(line.text) else null }
                val parsed = remember(line) { if (sent) QuoteMessage.parseQuotes(line.text) else null }
                parsed?.quotes?.let { SentQuote(it, 320.dp) }
                val prose = surface?.prose ?: parsed?.words ?: line.text
                if (prose.isNotBlank()) SelectionContainer {
                    Text(prose, if (sent) Modifier.background(c.userBubble, IYoungShapes.UserBubble).padding(12.dp) else Modifier,
                        style = IYoungType.Body, color = c.ink)
                }
                if (surface != null) {
                    val next = lines.getOrNull(index + 1)?.takeIf { it.role == "user" }?.text
                    MobileCardList(surface, interaction = CardInteraction(next), hasFiles = line.files.isNotEmpty())
                }
                val attachments: @Composable () -> Unit = {
                    for (file in line.files) ListRow(IYoungIcons.Doc, file.name, AttachmentLines.sizeLabel(file.size), first = true,
                        onClick = {
                            scope.launch {
                                val local = sync.original(owner, row.id, file) ?: return@launch failed()
                                if (!AttachFiles.openSynced(context, local, file.name, row.id)) failed()
                            }
                        }) {
                        IconButton(enabled = !preparing && saving == null, onClick = {
                            scope.launch {
                                preparing = true
                                try {
                                    // Verify before asking Android to create a user-owned destination.
                                    if (sync.original(owner, row.id, file) == null) return@launch failed()
                                    saving = file.sha256
                                    export.launch(file.name)
                                } finally { preparing = false }
                            }
                        }) {
                            Icon(IYoungIcons.Download, stringResource(R.string.voice_pack_download), Modifier.size(20.dp))
                        }
                    }
                }
                if (!sent && line.files.isNotEmpty()) {
                    val delivery = surface?.delivery ?: MobileCard("files", "Delivery", stringResource(R.string.file_library_title), "")
                    MobileCardView(delivery, files = attachments)
                } else attachments()
            }
        }
    }
}
