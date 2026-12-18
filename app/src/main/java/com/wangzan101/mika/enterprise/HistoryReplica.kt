package com.wangzan101.mika.enterprise

import com.wangzan101.mika.core.workspace.AtomicFiles
import com.wangzan101.mika.settings.KeyCipher
import java.io.File
import java.io.IOException
import java.nio.file.Files
import java.nio.file.StandardCopyOption
import kotlinx.coroutines.CancellationException
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json

@Serializable
internal data class HistorySummary(
    val id: String, val revision: Long = 0, val title: String = "", val updated: Long = 0,
    val local: String? = null, val pending: Boolean = false, val removing: Boolean = false,
    val files: Set<String> = emptySet(), val sources: Map<String, HistoryFile> = emptyMap(),
)

@Serializable
internal data class HistoryIndex(
    val cursor: Long = 0,
    val items: Map<String, HistorySummary> = emptyMap(),
    val approved: Map<String, Set<String>> = emptyMap(),
)

/** Single writer. The encrypted index is the commit point. An interrupted write can only leave an orphan. */
internal class HistoryReplica(
    root: File, private val key: KeyCipher, val id: HarnessIdentity, private val transport: HistoryTransport,
    private val onRemoved: (String) -> Unit = {},
) {
    private val folder = File(root, id.owner).also { it.mkdirs() }
    private val indexFile = File(folder, "index.bin")
    private val json = Json { ignoreUnknownKeys = true }
    @Volatile private var index = if (indexFile.exists()) {
        json.decodeFromString(HistoryIndex.serializer(), key.decrypt(indexFile.readBytes()).decodeToString())
    } else HistoryIndex()

    init {
        // Clean incomplete transfers and snapshots that lost the commit race to a process stop.
        folder.listFiles()?.filter { it.isDirectory && it.name.matches(Regex("[a-f0-9]{32}")) }?.forEach { dir ->
            val row = index.items[dir.name]
            if (row == null || row.removing) dir.deleteRecursively()
            else dir.listFiles()?.filterNot { it.name in row.files || it == body(row) }?.forEach { it.delete() }
        }
    }

    val rows get() = index.items.values.filterNot { it.removing }.sortedByDescending { it.updated }
    val pending get() = index.items.values.count { it.pending || it.removing }
    val removing get() = index.items.values.any { it.removing }
    fun bound(local: String) = index.items.values.firstOrNull { it.local == local && !it.removing }
    fun approved(local: String) = index.approved[local]
    fun approve(local: String, paths: Set<String>) {
        val all = index.approved[local].orEmpty() + paths
        if (index.approved[local] != all) commit(index.copy(approved = index.approved + (local to all)))
    }
    fun unbind(local: String) {
        commit(index.copy(approved = index.approved - local,
            items = index.items.mapValues { (_, row) -> if (row.local == local) row.copy(local = null) else row }))
    }
    private fun folder(thread: String) = File(folder, thread.also { require(it.matches(Regex("[0-9a-f]{32}"))) })
    private fun body(info: HistorySummary) = File(folder(info.id), "${info.revision}-${info.updated}-${info.pending}.bin")
    private fun cached(thread: String, item: HistoryFile) = File(folder(thread), item.sha256)

    fun source(thread: String, key: String): HistoryFile? = index.items[thread]?.sources?.get(key)
        ?.takeIf { cached(thread, it).let { f -> f.isFile && f.length() == it.size } }

    private fun commit(value: HistoryIndex) {
        val bytes = key.encrypt(json.encodeToString(HistoryIndex.serializer(), value).toByteArray())
        check(AtomicFiles.write(indexFile, bytes, durable = true))
        index = value
    }

    fun thread(thread: String): HistoryThread? {
        val info = index.items[thread]?.takeUnless { it.removing } ?: return null
        return json.decodeFromString(HistoryThread.serializer(), key.decrypt(body(info).readBytes()).decodeToString())
    }

    /** Stage only an original selected by the native client. No remote name is ever used as a path. */
    fun stage(thread: String, name: String, write: (File) -> Pair<Long, String>): HistoryFile {
        val dir = folder(thread).also { it.mkdirs() }
        val tmp = File.createTempFile("upload-", ".part", dir)
        try {
            val (length, digest) = write(tmp)
            val ref = HistoryFile(name, length, digest)
            Files.move(tmp.toPath(), cached(thread, ref).toPath(), StandardCopyOption.REPLACE_EXISTING)
            return ref
        } finally {
            tmp.delete()
        }
    }

    fun queue(
        local: String, title: String, messages: List<VisibleMessage>, thread: String = bound(local)?.id ?: historyId(),
        sources: Map<String, HistoryFile>? = null,
    ) {
        val current = index.items[thread]
        if (current != null && (current.removing || current.local != local)) return
        val item = HistoryThread(thread, current?.revision ?: 0, System.currentTimeMillis(), title, messages)
        if (this.thread(thread)?.matches(item) == true) return
        store(item, local, dirty = true, sources = sources)
    }

    fun remove(thread: String) {
        val current = index.items[thread] ?: return
        // Even a pending create may have reached the service before the phone lost its connection.
        commit(index.copy(items = index.items + (thread to current.copy(removing = true, pending = false, local = null)),
            approved = index.approved - current.local.orEmpty()))
        folder(thread).deleteRecursively()
        onRemoved(thread)
    }

    private fun forget(thread: String) {
        commit(index.copy(items = index.items - thread, approved = index.approved - index.items[thread]?.local.orEmpty()))
        folder(thread).deleteRecursively()
        onRemoved(thread)
    }

    private fun store(
        item: HistoryThread, local: String?, dirty: Boolean = false, sources: Map<String, HistoryFile>? = null,
    ) {
        val previous = index.items[item.id]
        val hashes = item.attachments().mapTo(mutableSetOf()) { it.sha256 }
        val active = (sources ?: previous?.sources.orEmpty()).filterValues { it.sha256 in hashes }
        val info = HistorySummary(item.id, item.revision, item.title, item.updated, local, dirty,
            files = hashes, sources = if (local == null) emptyMap() else active)
        folder(item.id).mkdirs()
        val dest = body(info)
        check(AtomicFiles.write(dest, key.encrypt(json.encodeToString(HistoryThread.serializer(), item).toByteArray()), durable = true))
        val rows = if (local == null) index.items else index.items.mapValues { (_, row) ->
            if (row.local == local && row.id != item.id) row.copy(local = null, pending = false, sources = emptyMap()) else row
        }
        commit(index.copy(items = rows + (item.id to info)))
        if (previous != null) {
            if (body(previous) != dest) body(previous).delete()
            (previous.files - info.files).forEach { File(folder(item.id), it).delete() }
        }
    }

    private suspend fun merge(remote: HistoryThread) {
        val here = index.items[remote.id]
        if (remote.deleted) {
            if (here != null) forget(remote.id)
            return
        }
        if (here != null && remote.revision <= here.revision) return
        if (here?.removing == true) {
            commit(index.copy(items = index.items + (remote.id to here.copy(revision = remote.revision))))
            return
        }
        val local = here?.local
        if (here?.pending == true && local != null) {
            val draft = requireNotNull(thread(remote.id))
            if (!draft.matches(remote)) {
                // No last-writer-wins: keep the user's local branch under a new cloud id.
                val fork = historyId()
                for (file in draft.attachments()) {
                    val original = download(draft.id, file)
                    stage(fork, file.name) { target -> original.inputStream().use { historyCopy(it, target) } }
                }
                store(draft.copy(id = fork, revision = 0), local, dirty = true, sources = here.sources)
                store(remote, null)
                return
            }
        }
        if (local != null && !here.pending && thread(remote.id)?.matches(remote) == false) {
            // A remote edit cannot replace a native transcript or get overwritten on a later local rename.
            unbind(local)
            store(remote, null)
        } else store(remote, local)
    }

    private suspend fun pull() {
        do {
            val page = transport.page(id, index.cursor)
            for (remote in page.items) merge(remote)
            if (page.next != index.cursor) commit(index.copy(cursor = page.next))
        } while (page.more)
    }

    suspend fun sync() {
        pull()
        if (pending == 0) return
        var failure: Exception? = null
        for (info in index.items.values.toList().sortedByDescending { it.removing }) {
            if (!info.pending && !info.removing) continue
            try {
                val snapshot = if (info.removing) HistoryThread(info.id, info.revision, 0, "", emptyList(), true)
                else requireNotNull(thread(info.id))
                var reply = transport.push(id, snapshot)
                if (reply is HistoryReply.Missing) {
                    val needed = reply.missing
                    for (file in snapshot.attachments().filter { it.sha256 in needed }) {
                        val original = cached(info.id, file)
                        if (!original.isFile || original.length() != file.size) throw IOException("Original not available")
                        transport.upload(id, info.id, file, original)
                    }
                    reply = transport.push(id, snapshot)
                }
                when (reply) {
                    is HistoryReply.Saved -> if (reply.item.deleted) forget(info.id) else store(reply.item, info.local)
                    is HistoryReply.Conflict -> merge(reply.item)
                    is HistoryReply.Missing -> throw IOException("Attachments still missing")
                }
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                failure = e
            }
        }
        pull()
        failure?.let { throw it }
    }

    suspend fun download(thread: String, file: HistoryFile): File {
        require(this.thread(thread)?.attachments()?.any { it.sha256 == file.sha256 && it.size == file.size } == true)
        val target = cached(thread, file)
        if (target.isFile && target.length() == file.size && target.inputStream().buffered().use { input ->
                val digest = java.security.MessageDigest.getInstance("SHA-256")
                val bytes = ByteArray(65536)
                while (true) {
                    val n = input.read(bytes)
                    if (n < 0) break
                    digest.update(bytes, 0, n)
                }
                digest.digest().joinToString("") { "%02x".format(it) } == file.sha256
            }) return target
        val part = File.createTempFile("receive-", ".part", folder(thread))
        try {
            transport.download(id, thread, file, part)
            Files.move(part.toPath(), target.toPath(), StandardCopyOption.REPLACE_EXISTING)
            return target
        } finally {
            part.delete()
        }
    }
}
