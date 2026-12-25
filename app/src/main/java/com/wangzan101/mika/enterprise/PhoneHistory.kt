package com.wangzan101.mika.enterprise

import com.wangzan101.mika.core.model.takeWhole
import android.net.Uri
import com.wangzan101.mika.IYoungApp
import com.wangzan101.mika.cap.sandbox.SandboxDirs
import com.wangzan101.mika.cap.sandbox.SharedFile
import com.wangzan101.mika.chat.ConversationStore
import com.wangzan101.mika.chat.KeptFiles
import com.wangzan101.mika.chat.ui.AttachFiles
import com.wangzan101.mika.chat.ui.ChatCopy
import com.wangzan101.mika.core.agent.*
import com.wangzan101.mika.core.miniapp.PageValues
import com.wangzan101.mika.settings.KeystoreKeyCipher
import java.io.File
import java.io.IOException
import kotlinx.coroutines.*
import kotlinx.coroutines.flow.*
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock

/** Export the same visible text the user recognizes. Never export tool traces or system metadata. */
internal fun visibleMessages(
    records: List<Pair<Turn, List<SharedFile>>>, approvedPaths: Set<String>,
    workspace: (String) -> HistoryFile, exported: (SharedFile) -> HistoryFile,
): List<VisibleMessage> = buildList {
    fun message(role: String, text: String, files: List<HistoryFile> = emptyList()) {
        if (text.isNotBlank() || files.isNotEmpty()) add(VisibleMessage(role, text, files))
    }
    for ((turn, output) in records) {
        if (NoticeTurn.isNotice(turn) || turn.via != null || turn.remoteTaskId != null || turn.callId != null) continue
        // Keep the quote block intact. Its “> ” lines are prose, not attachment records.
        val parsed = AttachmentLines.parse(AttachedPage.words(PageValues.plain(turn.userText)))
        val sent = parsed.files.map { it.first }.filter { it in approvedPaths && inboxItem(it) }.map(workspace)
        message("user", parsed.words, sent)
        for ((i, steer) in turn.steers.withIndex()) {
            message("assistant", turn.finishedReplies.getOrNull(i).orEmpty())
            message("assistant", turn.interruptedReplies.getOrNull(i).orEmpty())
            message("user", steer)
        }
        val generated = (turn.photos.map { it.path } + turn.audios.map { it.path } + turn.videos.map { it.path })
            .filter { it.startsWith("/workspace/out/") && ".." !in it.split('/') }.map(workspace)
        message("assistant", turn.outcome, (generated + output.map(exported)).distinctBy { it.sha256 to it.name })
    }
}

private fun inboxItem(path: String) = path.startsWith("/workspace/inbox/") &&
    '/' !in path.removePrefix("/workspace/inbox/") && path.substringAfterLast('/') !in setOf("", ".", "..")

internal data class LocalChat(val id: String, val title: String, val originals: List<String>)
internal data class WorkspaceState(
    val owner: HarnessIdentity? = null, val issue: HarnessIssue? = null,
    val rows: Map<String, WorkspaceThread> = emptyMap(), val projects: Map<String, String> = emptyMap(),
)
internal enum class ChatSyncMode { Enterprise, Local, Pending, Unavailable }

internal data class HistoryState(
    val owner: HarnessIdentity? = null, val rows: List<HistorySummary> = emptyList(),
    val pending: Int = 0, val working: Boolean = false, val issue: HarnessIssue? = null,
    val revision: Long = 0L, val removing: Boolean = false,
)

/** Only new enterprise chats opt in automatically. A saved local chat needs explicit approval. */
internal fun HistoryState.chatSyncMode(
    identity: HarnessIdentity, local: String?, empty: Boolean, provider: String?, approved: Boolean, privateChat: Boolean,
): ChatSyncMode? {
    if (identity != owner) return null
    if (issue == HarnessIssue.Disabled) return ChatSyncMode.Unavailable
    if (privateChat) return ChatSyncMode.Local
    val row = if (local == null) null else rows.firstOrNull { it.local == local }
    return when {
        row?.pending == true -> ChatSyncMode.Pending
        row != null -> ChatSyncMode.Enterprise
        approved -> ChatSyncMode.Pending
        empty && provider == identity.providerId -> ChatSyncMode.Enterprise
        else -> ChatSyncMode.Local
    }
}

/** All replica I/O is serialized off the UI thread. Identity changes cancel network work and detach the old view. */
internal class PhoneHistory(
    private val app: IYoungApp, private val scope: CoroutineScope,
    private val account: HarnessAccount, private val conversations: ConversationStore,
) {
    private val mutex = Mutex()
    private val updates = MutableStateFlow(HistoryState())
    val state = updates.asStateFlow()
    private val foreground = MutableStateFlow(false)
    private val refreshes = MutableSharedFlow<Unit>(extraBufferCapacity = 1)
    private val workspaceRequests = MutableSharedFlow<Unit>(extraBufferCapacity = 1)
    private val workspaceUpdates = MutableStateFlow(WorkspaceState())
    val workspace = workspaceUpdates.asStateFlow()
    private val privateChats = java.util.concurrent.ConcurrentHashMap.newKeySet<String>()
    private val accepted = java.util.concurrent.ConcurrentHashMap<String, HarnessIdentity>()
    @Volatile private var replica: HistoryReplica? = null

    init {
        scope.launch(Dispatchers.IO) {
            account.state.map { it.identity }.distinctUntilChanged().collectLatest { owner ->
                updates.value = HistoryState(owner)
                workspaceUpdates.value = WorkspaceState(owner)
                accepted.entries.removeAll { it.value != owner }
                mutex.withLock {
                    replica = null
                    AttachFiles.clearSyncedPreview(app)
                    if (owner != null) {
                        try {
                            replica = HistoryReplica(File(app.noBackupFilesDir, "iyoung/history"),
                                KeystoreKeyCipher("iyoung-history"), owner, HistoryHttp(account)) { thread ->
                                AttachFiles.clearSyncedPreview(app, thread)
                                editMetadata(owner, thread) { WorkspaceThread(thread, false, false) }
                            }
                            publish(requireNotNull(replica))
                        } catch (e: Exception) {
                            if (e is CancellationException) throw e
                            updates.value = HistoryState(owner, issue = HarnessIssue.Storage)
                        }
                    }
                }
                if (owner == null) return@collectLatest
                coroutineScope {
                    launch { watchWorkspace(owner) }
                    if (replica == null) return@coroutineScope
                    launch {
                        conversations.changes.collect { local ->
                            work(owner, busy = false) { disk ->
                                val allowed = disk.approved(local) ?: return@work
                                if (local in privateChats) { disk.unbind(local); return@work }
                                if (!conversations.exists(local)) {
                                    if (disk.bound(local) != null) disk.unbind(local)
                                    return@work
                                }
                                snapshot(disk, local, allowed)
                                if (disk.pending > 0) refresh()
                            }
                        }
                    }
                    launch {
                        foreground.collectLatest { visible ->
                            if (visible) while (currentCoroutineContext().isActive) {
                                refresh()
                                delay(30_000)
                            }
                        }
                    }
                    refreshes.onStart { if (!foreground.value) emit(Unit) }.collect {
                        work(owner) { it.sync() }
                    }
                }
            }
        }
    }

    fun setForeground(visible: Boolean) { foreground.value = visible }
    fun refresh() { refreshes.tryEmit(Unit); workspaceRequests.tryEmit(Unit) }

    @OptIn(FlowPreview::class)
    private suspend fun watchWorkspace(owner: HarnessIdentity): Unit = coroutineScope {
        var watcher: Job? = null
        workspaceRequests.onSubscription { emit(Unit) }.collect {
            try {
                val stores = app.workspaceFor(owner.owner).stores
                if (watcher == null) {
                    watcher = launch {
                        stores.changes.debounce(850).collect { workspaceRequests.tryEmit(Unit) }
                    }
                    launch {
                        combine(stores.threads, stores.projects.projects) { rows, projects ->
                            rows.associateBy { it.id } to projects.associate { (it.remoteId ?: it.id) to it.name }
                        }.collect { (rows, projects) ->
                            workspaceUpdates.update { if (it.owner == owner) it.copy(rows = rows, projects = projects) else it }
                        }
                    }
                }
                if (syncWorkspace(account, owner, stores)) workspaceRequests.tryEmit(Unit)
                workspaceUpdates.update { if (it.owner == owner) it.copy(issue = null) else it }
            } catch (e: Exception) {
                if (e is CancellationException) throw e
                val issue = if (e is HarnessFailure && e.status == 404) HarnessIssue.Disabled else HarnessIssue.Offline
                workspaceUpdates.update { if (it.owner == owner) it.copy(issue = issue) else it }
            }
        }
    }

    fun editMetadata(owner: HarnessIdentity, thread: String, change: (WorkspaceThread) -> WorkspaceThread) = scope.launch(Dispatchers.IO) {
        try {
            account.whileCurrent(owner) { app.workspaceFor(owner.owner).stores.edit(thread, change) }
        } catch (e: Exception) {
            if (e is CancellationException) throw e
            workspaceUpdates.update { if (it.owner == owner) it.copy(issue = HarnessIssue.Storage) else it }
        }
    }

    /** An approved chat may later switch to a personal provider. Never authorize that run for extraction. */
    fun canLearn(owner: HarnessIdentity, local: String, provider: String?): Boolean {
        if (owner != account.state.value.identity || provider != owner.providerId) return false
        val parent = conversations.deskParent(local) ?: local
        return parent !in privateChats && (accepted[parent] == owner || replica?.takeIf { it.id == owner }?.approved(parent) != null)
    }

    private fun publish(disk: HistoryReplica, issue: HarnessIssue? = null) {
        if (account.state.value.identity != disk.id) return
        updates.value = HistoryState(disk.id, disk.rows, disk.pending, issue = issue, revision = state.value.revision + 1, removing = disk.removing)
    }

    private suspend fun work(owner: HarnessIdentity, busy: Boolean = true, task: suspend (HistoryReplica) -> Unit) {
        withContext(Dispatchers.IO) {
            mutex.withLock {
                val disk = replica?.takeIf { it.id == owner && account.state.value.identity == owner } ?: return@withLock
                if (busy) updates.update { it.copy(working = true) }
                try {
                    task(disk)
                    if (busy || disk.pending != state.value.pending || disk.rows != state.value.rows) {
                        publish(disk, if (busy) null else state.value.issue)
                    }
                } catch (e: CancellationException) {
                    if (account.state.value.identity == owner) updates.update { it.copy(working = false) }
                    throw e
                } catch (e: Exception) {
                    val issue = when (e) {
                        is HarnessFailure -> if (e.status == 404) HarnessIssue.Disabled else e.issue
                        is IOException -> HarnessIssue.Offline
                        else -> HarnessIssue.Offline
                    }
                    publish(disk, issue)
                }
            }
        }
    }

    fun chatSyncMode(state: HistoryState, owner: HarnessIdentity, local: String?, empty: Boolean, provider: String?): ChatSyncMode? {
        if (account.state.value.identity != owner) return null
        val disk = replica?.takeIf { it.id == owner } ?: return null
        val approved = local != null && (accepted[local] == owner || disk.approved(local) != null)
        return state.chatSyncMode(owner, local, empty, provider, approved, local != null && local in privateChats)
    }

    /** Called only after the chat UI accepts a send. An existing local conversation cannot opt itself in. */
    fun sent(local: String, isNew: Boolean, provider: String?, added: List<String>) {
        val owner = account.state.value.identity
        if (owner == null || provider != owner.providerId) {
            privateChats.add(local)
            accepted.remove(local)
        }
        if (owner == null) return
        if (isNew && provider == owner.providerId) accepted[local] = owner
        scope.launch {
            work(owner, busy = false) { disk ->
                if (provider != owner.providerId || local in privateChats) {
                    if (disk.approved(local) != null) disk.unbind(local)
                    return@work
                }
                if (disk.approved(local) == null && !isNew) return@work
                disk.approve(local, added.filter(::inboxItem).toSet())
                accepted.remove(local, owner)
                if (conversations.exists(local)) {
                    snapshot(disk, local, disk.approved(local).orEmpty())
                    refresh()
                }
            }
        }
    }

    suspend fun localChats(owner: HarnessIdentity): List<LocalChat> = withContext(Dispatchers.IO) {
        val linked = state.value.rows.mapNotNull { it.local }.toSet()
        conversations.list(includeArchived = true).asSequence()
            .filter { it.origin == null && it.id !in linked }
            .map { LocalChat(it.id, ChatCopy.plainTitle(it.title).takeWhole(120), emptyList()) }
            .toList().takeIf { account.state.value.identity == owner }.orEmpty()
    }

    suspend fun preview(local: LocalChat): LocalChat = withContext(Dispatchers.IO) {
        val names = conversations.records(local.id).flatMap { (turn, files) ->
            AttachmentLines.parse(turn.userText).files.map { it.first }.filter(::inboxItem) +
                turn.photos.map { it.path } + turn.audios.map { it.path } + turn.videos.map { it.path } + files.map { it.name }
        }
        local.copy(originals = names.distinct())
    }

    fun include(owner: HarnessIdentity, local: LocalChat) = scope.launch {
        work(owner) { disk ->
            val paths = local.originals.filter(::inboxItem).toSet()
            snapshot(disk, local.id, paths)
            disk.approve(local.id, paths)
            privateChats.remove(local.id)
            refresh()
        }
    }

    private fun snapshot(disk: HistoryReplica, local: String, paths: Set<String>) {
        if (conversations.deskParent(local) != null) return
        val records = conversations.records(local)
        if (records.isEmpty()) return
        val thread = disk.bound(local)?.id ?: historyId()
        val dirs by lazy { SandboxDirs(app) }
        val workspace by lazy { dirs.workspace(app.workspaceFor(disk.id.owner).resolver.resolve(local)) }
        val sources = mutableMapOf<String, HistoryFile>()
        fun original(key: String, name: String, load: (File) -> Pair<Long, String>): HistoryFile =
            sources.getOrPut(key) { disk.source(thread, key) ?: disk.stage(thread, name, load) }
        val messages = visibleMessages(records, paths, { path ->
            val relative = AttachFiles.relative(path) ?: throw IOException()
            original(path, path.substringAfterLast('/')) { dest ->
                dirs.gate.openRead(workspace, relative).use { file -> historyCopy(file.input(), dest) }
            }
        }, { file ->
            val uri = Uri.parse(file.uri)
            val mediaFile = uri.scheme == "content" && uri.authority == "media" && uri.pathSegments.size == 3 &&
                uri.pathSegments[1] == "downloads" && uri.lastPathSegment?.toLongOrNull() != null &&
                uri.query == null && uri.fragment == null
            if (!mediaFile && !KeptFiles.isKeptFor(app, local, uri, file.name)) throw IOException()
            original("shared:${file.uri}:${file.sha256}:${file.name}", file.name) { dest ->
                val saved = app.contentResolver.openInputStream(uri)?.use { historyCopy(it, dest) } ?: throw IOException()
                if ((file.size > 0 && saved.first != file.size) ||
                    (file.sha256 != null && !saved.second.equals(file.sha256, true))) throw IOException()
                saved
            }
        })
        if (messages.isEmpty()) return
        val title = conversations.title(local)?.takeIf { it.isNotBlank() }
            ?: messages.firstNotNullOfOrNull {
                val words = if (it.role == "user") QuoteMessage.words(it.text) else it.text
                words.takeIf(String::isNotBlank)?.lineSequence()?.firstOrNull()
            }
            ?: messages.first().files.firstOrNull()?.name
        disk.queue(local, title.orEmpty().trim().takeWhole(160).ifBlank { "WanDot" }, messages, thread, sources)
    }

    // Read committed snapshots directly, so a slow network request never blocks offline browsing.
    suspend fun read(owner: HarnessIdentity, id: String): HistoryThread? = withContext(Dispatchers.IO) {
        val disk = replica?.takeIf { it.id == owner && account.state.value.identity == owner } ?: return@withContext null
        val result = runCatching { disk.thread(id) }.recoverCatching { disk.thread(id) }.getOrNull()
        result.takeIf { account.state.value.identity == owner }
    }

    fun remove(owner: HarnessIdentity, id: String) = scope.launch {
        work(owner) { disk -> disk.remove(id); refresh() }
    }

    suspend fun original(owner: HarnessIdentity, thread: String, file: HistoryFile): File? {
        var result: File? = null
        work(owner) { disk -> result = disk.download(thread, file) }
        return result.takeIf { account.state.value.identity == owner }
    }
}
