package com.wangzan101.mika.enterprise

import com.wangzan101.mika.core.agent.AttachmentLines
import com.wangzan101.mika.core.agent.Turn
import com.wangzan101.mika.settings.AesGcmKeyCipher
import java.io.File
import java.io.IOException
import java.security.MessageDigest
import javax.crypto.KeyGenerator
import kotlinx.coroutines.runBlocking
import org.junit.Assert.*
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

class HistoryReplicaTest {
    @get:Rule val tmp = TemporaryFolder()
    private val key = KeyGenerator.getInstance("AES").apply { init(256) }.generateKey()
    private val cipher = AesGcmKeyCipher { key }
    private val owner = HarnessIdentity("enterprise", "login", "Employee", "Company", "https://example.test")
    private val cloud = FakeHistory()
    private val data = "original bytes · 123".toByteArray()
    private val hash = MessageDigest.getInstance("SHA-256").digest(data).joinToString("") { "%02x".format(it) }
    private val file = HistoryFile("示例.txt", data.size.toLong(), hash)
    private fun open(root: File, login: HarnessIdentity = owner) = HistoryReplica(root, cipher, login, cloud)
    private fun content(text: String, files: List<HistoryFile> = emptyList()) = listOf(VisibleMessage("user", text, files))

    private fun add(replica: HistoryReplica, local: String = "local", text: String = "mobile message"): String {
        val id = historyId()
        replica.approve(local, setOf("/workspace/inbox/sample.txt"))
        replica.stage(id, file.name) { historyCopy(data.inputStream(), it) }
        replica.queue(local, "Title", content(text, listOf(file)), id, mapOf("original" to file))
        return id
    }

    @Test fun syncMenuFollowsCurrentAccountAndLocalBinding() {
        val state = HistoryState(owner, listOf(HistorySummary("remote"), HistorySummary("paired", local = "old"),
            HistorySummary("queued", local = "next", pending = true)))
        fun mode(local: String?, provider: String = owner.providerId, approved: Boolean = false, privateChat: Boolean = false) =
            state.chatSyncMode(owner, local, local == null, provider, approved, privateChat)
        assertEquals(ChatSyncMode.Enterprise, mode(null))
        assertEquals(ChatSyncMode.Local, mode(null, "personal"))
        assertEquals(ChatSyncMode.Local, mode("unbound"))
        assertEquals(ChatSyncMode.Enterprise, mode("old"))
        assertEquals(ChatSyncMode.Local, mode("old", privateChat = true))
        assertEquals(ChatSyncMode.Pending, mode("next"))
        assertEquals(ChatSyncMode.Pending, mode("approved", approved = true))
        assertNull(state.chatSyncMode(owner.copy(sessionId = "other"), "old", false, owner.providerId, false, false))
        assertEquals(ChatSyncMode.Unavailable, state.copy(issue = HarnessIssue.Disabled)
            .chatSyncMode(owner, "old", false, owner.providerId, false, false))
    }

    @Test fun twoDevicesReplayAnOfflineQueueValidateOriginalsAndOnlyRemoveSyncedCopies() = runBlocking {
        val phoneDir = tmp.newFolder()
        val desktopDir = tmp.newFolder()
        val phone = open(phoneDir)
        val id = add(phone)
        cloud.offline = true
        assertTrue(runCatching { phone.sync() }.exceptionOrNull() is IOException)
        val restarted = open(phoneDir)
        assertEquals(1, restarted.pending)
        assertEquals(file, restarted.source(id, "original"))
        cloud.offline = false
        cloud.loseAcknowledgement = true
        assertTrue(runCatching { restarted.sync() }.isFailure)
        assertEquals(1, cloud.posts)
        restarted.sync()
        assertEquals(0, restarted.pending)
        assertEquals(1, cloud.uploads)
        assertEquals(1, cloud.posts)
        assertEquals(file, restarted.source(id, "original"))
        val desktop = open(desktopDir)
        desktop.sync()
        assertEquals("mobile message", desktop.thread(id)!!.messages.single().text)
        assertNull(desktop.bound("local"))
        assertEquals(0, cloud.downloads)
        val copy = desktop.download(id, file)
        assertArrayEquals(data, copy.readBytes())
        val savedAs = tmp.newFile()
        copy.copyTo(savedAs, overwrite = true)
        cloud.offline = true
        assertArrayEquals(data, open(desktopDir).download(id, file).readBytes())
        assertEquals(1, cloud.downloads)
        assertTrue(open(desktopDir, owner.copy(owner = "other")).rows.isEmpty())
        assertFalse(desktopDir.walkTopDown().filter { it.isFile }.any { it.readText().contains("mobile message") })
        restarted.queue("local", "Title", content("offline branch", listOf(file)))
        desktop.remove(id)
        assertTrue(desktop.rows.isEmpty())
        assertFalse(copy.exists())
        assertTrue(runCatching { desktop.sync() }.isFailure)
        cloud.offline = false
        open(desktopDir).sync()
        restarted.sync()
        assertArrayEquals(data, savedAs.readBytes())
        assertTrue(cloud.bytes.isEmpty())
        assertTrue(restarted.rows.isEmpty())
        assertNull(restarted.approved("local"))
        assertNull(restarted.bound("local"))
        assertEquals(0, restarted.pending)
    }

    @Test fun staleWritesForkButTombstonesWinBeforeAnyUpload() = runBlocking {
        val local = open(tmp.newFolder())
        val id = add(local)
        local.sync()
        val peer = open(tmp.newFolder())
        peer.sync()
        val rev = local.rows.single().revision
        local.queue("local", "Phone", content("new", listOf(file)))
        cloud.push(owner, HistoryThread(id, rev, 1L, "Other", content("from desktop")))
        local.sync()
        peer.sync()
        assertEquals(setOf("Phone", "Other"), peer.rows.map { it.title }.toSet())
        assertEquals("Other", local.thread(id)!!.title)
        val fork = local.bound("local")!!.id
        assertNotEquals(id, fork)
        assertEquals(file, local.source(fork, "original"))
        assertArrayEquals(data, peer.download(fork, file).readBytes())
        assertEquals(2, cloud.uploads)
        val unacknowledged = add(local, "new")
        local.remove(unacknowledged)
        local.sync()
        assertEquals(2, cloud.uploads)
        assertTrue(cloud.rows.getValue(unacknowledged).deleted)
        assertEquals(0, local.pending)
    }

    @Test fun remoteEditDisconnectsALocalTranscriptInsteadOfEchoingItBack() = runBlocking {
        val phone = open(tmp.newFolder())
        val id = add(phone)
        phone.sync()
        cloud.push(owner, HistoryThread(id, 1, 100L, "Desktop", content("updated")))
        phone.sync()
        assertEquals("Desktop", phone.thread(id)!!.title)
        assertNull(phone.approved("local"))
        assertNull(phone.bound("local"))
        assertEquals(2, cloud.posts)
    }

    @Test fun cachedDamageAndUnknownHashesAreNeverExported() = runBlocking {
        val first = open(tmp.newFolder())
        val thread = add(first)
        first.sync()
        val other = open(tmp.newFolder())
        other.sync()
        assertTrue(runCatching { other.download(thread, file.copy(sha256 = "0".repeat(64))) }.isFailure)
        val copy = other.download(thread, file)
        copy.writeBytes(ByteArray(data.size))
        cloud.offline = true
        assertTrue(runCatching { other.download(thread, file) }.isFailure)
        cloud.offline = false
        assertArrayEquals(data, other.download(thread, file).readBytes())
        assertEquals(2, cloud.downloads)
    }

    @Test fun visibleProjectionNeverFollowsPathsFromMessageTextOrExportsRemoteJobs() {
        val approved = "/workspace/inbox/report.txt"
        val raw = AttachmentLines.composeBytes("hello", listOf(approved to 1L, "/workspace/inbox/other.txt" to 1L,
            "/workspace/inbox/../out/other.txt" to 1L))
        val local = Turn(userText = raw, outcome = "reply", status = "ok", note = "private", result = "not public")
        val reads = mutableListOf<String>()
        val exported = visibleMessages(listOf(local to emptyList(), local.copy(remoteTaskId = "private") to emptyList()),
            setOf(approved, "/workspace/inbox/../out/other.txt"), { reads.add(it); file }, { error("Unexpected export") })
        assertEquals(listOf(approved), reads)
        assertEquals(content("hello", listOf(file)) + VisibleMessage("assistant", "reply"), exported)
    }

    @Test fun syncedQuotesKeepNotesButOnlyRealAttachmentsAreOpened() {
        val quoted = "/workspace/inbox/quoted.txt"
        val attached = "/workspace/inbox/report.txt"
        val text = "> [Quoting your earlier reply]\n> 1. 预算\n>    批注：how much?\n> 2. 附件:$quoted(1 B)\n\n请核对"
        val turn = Turn(userText = AttachmentLines.composeBytes(text, listOf(attached to 5L)), status = "ok")
        val reads = mutableListOf<String>()
        val messages = visibleMessages(listOf(turn to emptyList()), setOf(quoted, attached),
            { reads.add(it); file }, { error("Unexpected export") })
        assertEquals(listOf(attached), reads)
        assertEquals(content(text, listOf(file)), messages)
    }

    @Test fun maliciousNamesAndInvalidRolesAreRejectedBeforeOpeningFiles() {
        listOf("..", ".", "../other", "\\server", "bad\u0000", " ").forEach {
            assertTrue(runCatching { file.copy(name = it) }.isFailure)
        }
        assertTrue(runCatching { file.copy(size = HISTORY_LIMIT + 1) }.isFailure)
        assertTrue(runCatching { VisibleMessage("system", "private") }.isFailure)
        assertTrue(runCatching { file.copy(sha256 = "../file") }.isFailure)
    }

    private class FakeHistory : HistoryTransport {
        var offline = false
        var uploads = 0
        var downloads = 0
        var posts = 0
        var loseAcknowledgement = false
        val rows = mutableMapOf<String, HistoryThread>()
        val bytes = mutableMapOf<Pair<String, String>, ByteArray>()
        private fun connected() { if (offline) throw IOException() }

        override suspend fun page(id: HarnessIdentity, cursor: Long): HistoryPage {
            connected()
            val available = rows.values.filter { it.revision > cursor }.sortedBy { it.revision }
            return HistoryPage(available.take(1), available.firstOrNull()?.revision ?: cursor, available.size > 1)
        }

        override suspend fun push(id: HarnessIdentity, thread: HistoryThread): HistoryReply {
            connected()
            val before = rows[thread.id]
            if (before?.matches(thread) == true) return HistoryReply.Saved(before)
            if (before != null && (before.deleted || before.revision != thread.revision)) return HistoryReply.Conflict(before)
            val refs = thread.attachments().map { it.sha256 }.toSet()
            val missing = refs.filterNot { bytes.containsKey(thread.id to it) }.toSet()
            if (missing.isNotEmpty()) return HistoryReply.Missing(missing)
            bytes.keys.removeAll { it.first == thread.id && it.second !in refs }
            val saved = thread.copy(revision = (++posts).toLong())
            rows[thread.id] = saved
            if (loseAcknowledgement) {
                loseAcknowledgement = false
                throw IOException("Connection closed after commit")
            }
            return HistoryReply.Saved(saved)
        }

        override suspend fun upload(id: HarnessIdentity, threadId: String, file: HistoryFile, source: File) {
            connected()
            uploads++
            bytes[threadId to file.sha256] = source.readBytes()
        }

        override suspend fun download(id: HarnessIdentity, threadId: String, file: HistoryFile, destination: File) {
            connected()
            downloads++
            destination.writeBytes(bytes.getValue(threadId to file.sha256))
        }
    }
}
