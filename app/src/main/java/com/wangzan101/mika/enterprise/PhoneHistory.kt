package com.wangzan101.mika.enterprise

import android.net.Uri
import com.wangzan101.mika.IYoungApp
import com.wangzan101.mika.cap.sandbox.SandboxDirs
import com.wangzan101.mika.cap.sandbox.SharedFile
import com.wangzan101.mika.chat.ConversationStore
import com.wangzan101.mika.chat.KeptFiles
import com.wangzan101.mika.chat.WorkspaceResolver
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
internal data class HistoryState(
    val owner: HarnessIdentity? = null, val rows: List<HistorySummary> = emptyList(),
    val pending: Int = 0, val working: Boolean = false, val issue: HarnessIssue? = null,
    val revision: Long = 0L, val removing: Boolean = false,
)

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
    @Volatile private var replica: HistoryReplica? = null

    init {
        scope.launch(Dispatchers.IO) {
            account.state.map { it.identity }.distinctUntilChanged().collectLatest { owner ->
                updates.value = HistoryState(owner)
                mutex.withLock {
                    replica = null
                    AttachFiles.clearSyncedPreview(app)
                    if (owner != null) {
                        try {
                            replica = HistoryReplica(File(app.noBackupFilesDir, "iyoung/history"),
                                KeystoreKeyCipher("iyoung-history"), owner, HistoryHttp(account)) { AttachFiles.clearSyncedPreview(app, it) }
                            publish(requireNotNull(replica))
                        } catch (e: Exception) {
                            if (e is CancellationException) throw e
                            updates.value = HistoryState(owner, issue = HarnessIssue.Storage)
                        }
                    }
                }
                if (owner == null || replica == null) return@collectLatest
                coroutineScope {
                    launch {
                        conversations.changes.collect { local ->
                            work(owner, busy = false) { disk ->
                                val allowed = disk.approved(local) ?: return@work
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
    fun refresh() { refreshes.tryEmit(Unit) }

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

    /** Called only after the chat UI accepts a send. An existing local conversation cannot opt itself in. */
    fun sent(local: String, isNew: Boolean, provider: String?, added: List<String>) {
        val owner = account.state.value.identity ?: return
        scope.launch {
            work(owner, busy = false) { disk ->
                if (disk.approved(local) == null && !(isNew && provider == owner.providerId)) return@work
                disk.approve(local, added.filter(::inboxItem).toSet())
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
            .map { LocalChat(it.id, ChatCopy.plainTitle(it.title).take(120), emptyList()) }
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
            refresh()
        }
    }

    private fun snapshot(disk: HistoryReplica, local: String, paths: Set<String>) {
        if (conversations.deskParent(local) != null) return
        val records = conversations.records(local)
        if (records.isEmpty()) return
        val thread = disk.bound(local)?.id ?: historyId()
        val dirs by lazy { SandboxDirs(app) }
        val workspace by lazy { dirs.workspace(WorkspaceResolver.resolveFor(app, local)) }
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
        disk.queue(local, title.orEmpty().trim().take(160).ifBlank { "WanDot" }, messages, thread, sources)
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
