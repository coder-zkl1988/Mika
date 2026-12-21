package com.wangzan101.mika.enterprise

import com.wangzan101.mika.chat.ProjectStore
import com.wangzan101.mika.core.learn.memory.*
import com.wangzan101.mika.core.learn.skills.*
import com.wangzan101.mika.core.model.oauth.Pkce
import com.wangzan101.mika.core.prompt.PersonaStyle
import okhttp3.HttpUrl.Companion.toHttpUrl
import okhttp3.Request
import com.wangzan101.mika.memory.EncryptedMemoryFile
import com.wangzan101.mika.settings.*
import com.wangzan101.mika.skills.PersonalSkillFiles
import java.io.File
import java.util.UUID
import javax.crypto.KeyGenerator
import kotlinx.coroutines.*
import kotlinx.serialization.json.*
import okhttp3.OkHttpClient
import okhttp3.mockwebserver.MockResponse
import okhttp3.mockwebserver.MockWebServer
import org.junit.*
import org.junit.Assert.*
import org.junit.rules.TemporaryFolder

class MobileWorkspaceTest {
    @get:Rule val tmp = TemporaryFolder()
    private val key = KeyGenerator.getInstance("AES").apply { init(256) }.generateKey()
    private val cipher = AesGcmKeyCipher { key }
    private val fixture get() = Json.parseToJsonElement(File("../docs/mobile-workspace-v1.json").readText()).jsonObject
    private val remote get() = WorkspaceWire.decode(fixture)
    private val empty = WorkspaceData.Empty

    private inner class Native(val root: File = tmp.newFolder()) {
        val memory = MemoryStore(EncryptedMemoryFile(root, cipher) { 10L }, { 10L }, { UUID.randomUUID().toString() })
        val skills = PersonalSkillFiles(root)
        val projects = ProjectStore(File(root, "projects"))
        val personas = PersonaStore(File(root, "settings"))
        val tasks = RecommendedTaskStore(File(root, RecommendedTaskStore.FILE), account = true) { "new" }
        val stores = WorkspaceStores(root, cipher, memory, skills, projects, personas, tasks)
    }

    @Test fun sharedFixtureRoundTripAndRequiredDefaults() {
        assertEquals(7L, remote.revision)
        assertEquals("Pip", remote.data.persona!!.nickname)
        assertEquals(fixture, WorkspaceWire.encode(remote))
        val encoded = WorkspaceWire.encode(remote.copy(data = empty.copy(tasks = listOf(WorkspaceTask("x", "Title", "Text", false)))))
        assertEquals(false, encoded.obj("data")!!["tasks"]!!.jsonArray.single().jsonObject.bool("fillIn"))
        assertTrue(runCatching { WorkspaceWire.decode(JsonObject(fixture + ("revision" to JsonPrimitive("7")))) }.isFailure)
    }

    @Test fun rejectsInvalidDocumentsBeforeApplying() {
        val data = remote.data
        val task = data.tasks.single()
        val skill = data.skills.single()
        listOf(data.copy(tasks = listOf(task, task)), data.copy(skills = listOf(skill.copy(id = "../other"))),
            data.copy(skills = listOf(skill.copy(markdown = skill.markdown + "x".repeat(256 * 1024)))),
            data.copy(tasks = listOf(task.copy(text = "x".repeat(8001)))), data.copy(projects = emptyList()),
            data.copy(memories = listOf(data.memories.single().copy(text = "x".repeat(501)))),
            data.copy(persona = data.persona!!.copy(prompt = "x".repeat(4001)))).forEach {
            assertTrue(runCatching { WorkspaceWire.encode(remote.copy(data = it)) }.isFailure)
        }
    }

    @Test fun importedLongMemoryCanBeEditedWithoutWeakeningAutomaticLimits() {
        val phone = Native()
        val long = "🍵".repeat(499) + "茶"
        val imported = remote.data.memories.single().copy(text = long)
        phone.stores.acknowledge(empty, remote.copy(data = empty.copy(memories = listOf(imported))))
        val edit = long.dropLast(1) + "水"
        val manual = MemorySource("manual", atMs = 11)
        phone.memory.update(imported.id, edit, null, manual, userAsked = true).getOrThrow()
        assertEquals(edit, Native(phone.root).stores.snapshot().memories.single().text)
        assertEquals(500, MemoryStore.storedLength(edit))
        assertTrue(phone.memory.update(imported.id, edit + "!", null, manual, userAsked = true).isFailure)
        assertTrue(phone.memory.update(imported.id, edit, null, manual).isFailure)
    }

    @Test fun privateCodesAndDefaultPersonaAreNotUploaded() {
        val phone = Native()
        phone.personas.replaceActive("", "", PersonaStyle.DEFAULT)
        val source = MemorySource("manual", atMs = 1)
        for (text in listOf("動態碼 1234", "API_KEY=example", "Bearer abcd", "sk-example-test")) {
            phone.memory.add(MemoryKind.fact, text, emptyList(), source, true).getOrThrow()
        }
        assertEquals(empty, phone.stores.snapshot())
        phone.stores.acknowledge(empty, remote)
        assertEquals(5, phone.memory.items.value.size)
        assertEquals(remote.data, phone.stores.snapshot())
    }

    @Test fun mergePrefersRemoteEditsDeletesAndLocalReordering() {
        val a = WorkspaceTask("a", "A", "text", false)
        val b = a.copy(id = "b"); val c = a.copy(id = "c"); val d = a.copy(id = "d")
        val base = empty.copy(tasks = listOf(a, b, c, d))
        val here = base.copy(tasks = listOf(c.copy(title = "L"), b, a.copy(title = "L")))
        val there = base.copy(tasks = listOf(a.copy(title = "R"), b.copy(title = "R"), d.copy(title = "R")))
        assertEquals(listOf(b.copy(title = "R"), a.copy(title = "R")), mergeWorkspace(base, here, there).tasks)
        assertEquals(there, mergeWorkspace(base, base, there))
        assertEquals(here, mergeWorkspace(base, here, base))
    }

    @Test fun nativeStoresPersistAndIsolateOwnersAndInFlightChanges() {
        val phone = Native()
        assertFalse(phone.stores.acknowledge(empty, remote))
        assertEquals("Pip", phone.personas.active()?.nickname)
        val project = phone.projects.projects.value.single()
        assertEquals("Research", project.name)
        assertNotEquals("project-1", project.id)
        assertEquals("Brief", phone.tasks.tasks.value.single().title)
        assertTrue(phone.memory.items.value.single().pinned)
        assertEquals(SkillStatus.trial, phone.skills.list().single().status)
        assertEquals(remote, Native(phone.root).stores.base)
        assertEquals(remote.data, Native(phone.root).stores.snapshot())
        assertEquals(empty, Native().stores.snapshot())
        val sent = phone.stores.snapshot()
        phone.tasks.update("task-1", "Newer", "local edit")
        phone.stores.edit(remote.data.threads.single().id) { it.copy(archived = true) }
        assertTrue(phone.stores.acknowledge(sent, remote.copy(revision = 8, data = remote.data.copy(persona = null))))
        assertEquals("Newer", phone.tasks.tasks.value.single().title)
        assertTrue(phone.stores.threads.value.single().archived)
        assertNull(phone.personas.active())
        assertEquals(8L, phone.stores.base?.revision)
    }

    @Test fun sensitiveNotesSourcesSeedsDraftsAndScriptFilesStayPrivate() {
        val phone = Native()
        phone.tasks.ensureLoaded { listOf("seed" to "seed") }
        val note = MemorySource("user_said", "private quote", "private conversation", 8)
        phone.memory.add(MemoryKind.fact, "password: 123456", emptyList(), note, true).getOrThrow()
        phone.memory.add(MemoryKind.fact, "prefers tea", listOf("private keyword"), note, true).getOrThrow()
        val row = remote.data.skills.single()
        val skill = PersonalSkill(row.id, row.markdown, SkillStatus.active, null, null, 12, emptyList())
        phone.skills.putPending("pending", skill)
        phone.skills.putImported(skill, mapOf("scripts/a.py" to "not exported".toByteArray()), null)
        val snapshot = phone.stores.snapshot()
        assertEquals("prefers tea", snapshot.memories.single().text)
        assertFalse(WorkspaceWire.encode(remote.copy(data = snapshot)).toString().contains("private"))
        assertTrue(snapshot.tasks.isEmpty() && snapshot.skills.isEmpty())
        assertTrue(runCatching { phone.stores.acknowledge(snapshot, remote) }.isFailure)
        assertEquals(2, phone.memory.items.value.size)
        assertEquals(listOf("scripts/a.py"), phone.skills.files(row.id))
        assertNull(phone.stores.base)
    }

    /** Run before and after Swift's testImportedWorkspaceCanBeEdited in test-simulator.sh. */
    @Test fun simulatorRoundTrip() = runBlocking {
        val origin = requireNotNull(System.getenv("HIYOUNG_TEST_ORIGIN"))
        require(Regex("http://127\\.0\\.0\\.1:[0-9]+").matches(origin))
        val api = HarnessApi(OkHttpClient())
        val verifier = Pkce.verifier()
        val state = Pkce.verifier()
        val redirect = "http://127.0.0.1:49684/dsh/callback"
        val auth = api.authorize(origin, redirect, verifier, state)
        val callback = api.http.newCall(Request.Builder().url(auth.url).build()).execute().use {
            assertEquals(302, it.code)
            requireNotNull(it.header("Location")).toHttpUrl()
        }
        assertEquals(redirect, callback.newBuilder().query(null).build().toString())
        assertEquals(auth.id, callback.queryParameter("auth_id"))
        assertEquals(state, callback.queryParameter("state"))
        val vault = HarnessVault(tmp.newFolder(), cipher)
        vault.save(api.exchange(origin, auth, verifier, requireNotNull(callback.queryParameter("identity_ticket"))))
        val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)
        try {
            val account = HarnessAccount(scope, ProviderStore(tmp.newFolder(), cipher), vault, api, Dispatchers.Unconfined, origin)
            account.restore()
            val owner = requireNotNull(account.state.value.identity)
            val phone = Native()
            val thread = HistoryHttp(account).page(owner, 0).items.single()
            assertEquals("联调记录.txt", thread.attachments().single().name)
            assertFalse(syncWorkspace(account, owner, phone.stores))
            when (System.getProperty("workspacePhase")) {
                "seed" -> {
                    assertEquals(0L, phone.stores.base?.revision)
                    phone.personas.replaceActive("Pip", "Lead with the answer.", PersonaStyle(PersonaStyle.Base.Crisp))
                    val source = MemorySource("user_said", "private quote", "private conversation", 8)
                    phone.memory.add(MemoryKind.preference, "我喜欢喝茶", emptyList(), source, true).getOrThrow()
                    phone.memory.setPinned(phone.memory.items.value.single().id, true)
                    phone.memory.add(MemoryKind.fact, "password: 123456", emptyList(), source, true).getOrThrow()
                    val group = phone.projects.create("Research").getOrThrow()
                    assertNull(phone.tasks.add("Brief", "Summarize {{topic}}", true))
                    val skill = remote.data.skills.single()
                    phone.skills.put(PersonalSkill(skill.id, skill.markdown, SkillStatus.active, null, null, 12, emptyList()))
                    phone.stores.edit(thread.id) { it.copy(pinned = true, projectID = group.id) }
                    assertFalse(syncWorkspace(account, owner, phone.stores))
                    assertEquals(1L, phone.stores.base?.revision)
                    assertEquals(1, phone.stores.base!!.data.memories.size)
                    assertEquals(2, phone.memory.items.value.size)
                }
                "verify" -> {
                    assertEquals(2L, phone.stores.base?.revision)
                    assertEquals("Pip", phone.personas.active()?.nickname)
                    assertEquals(PersonaStyle.Base.Warm, phone.personas.active()?.style?.base)
                    assertEquals("我喜欢喝绿茶", phone.memory.items.value.single().content)
                    assertFalse(phone.memory.items.value.single().pinned)
                    assertEquals("new", phone.tasks.tasks.value.single().id)
                    assertEquals("Updated brief", phone.tasks.tasks.value.single().title)
                    assertFalse(phone.tasks.tasks.value.single().fillIn)
                    assertEquals(SkillStatus.suspended, phone.skills.list().single().status)
                    assertTrue(phone.skills.list().single().markdown.endsWith("List two priorities."))
                    val project = phone.projects.projects.value.single()
                    assertEquals("Research 研究", project.name)
                    assertNotEquals(project.id, project.remoteId)
                    assertEquals(WorkspaceThread(thread.id, false, true, project.remoteId), phone.stores.threads.value.single())
                    assertEquals("Shared meeting", thread.title)
                }
                else -> error("Unknown workspace phase")
            }
            val before = phone.stores.base
            assertFalse(syncWorkspace(account, owner, phone.stores))
            assertEquals(before, phone.stores.base)
            assertEquals(before?.data, Native(phone.root).stores.snapshot())
        } finally { scope.cancel() }
    }

    @Test fun authenticatedGetFirstConflictRetryAndFailureIsolation() = runBlocking {
        val phone = Native()
        phone.tasks.add("Local", "Text")
        val local = phone.stores.snapshot()
        val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)
        try {
            MockWebServer().use { server ->
                server.start()
                val origin = "http://127.0.0.1:${server.port}"
                val vault = HarnessVault(tmp.newFolder(), cipher)
                val account = HarnessAccount(scope, ProviderStore(tmp.newFolder(), cipher), vault, HarnessApi(OkHttpClient()), Dispatchers.Unconfined, origin)
                vault.save(HarnessSession(origin, "5", "42", "Tenant", "Test", "access", "refresh", Long.MAX_VALUE, Long.MAX_VALUE, "sid"))
                account.restore()
                val owner = requireNotNull(account.state.value.identity)
                fun receive(snapshot: WorkspaceSnapshot, status: String? = null) {
                    val body = WorkspaceWire.encode(snapshot)
                    server.enqueue(MockResponse().setBody((if (status == null) body else JsonObject(body + ("status" to JsonPrimitive(status)))).toString()))
                }
                val first = remote.copy(data = empty, revision = 0)
                val saved = remote.copy(revision = 8, data = mergeWorkspace(empty, local, remote.data))
                receive(first); receive(remote, "conflict"); receive(saved, "saved")
                assertFalse(syncWorkspace(account, owner, phone.stores))
                listOf(null, first.copy(data = local), saved.copy(revision = 7)).forEach { expected ->
                    val request = server.takeRequest()
                    assertEquals("Bearer access", request.getHeader("Authorization"))
                    assertEquals("/api/v1/dsh/mobile-workspace", request.path)
                    assertEquals(if (expected == null) "GET" else "POST", request.method)
                    if (expected != null) assertEquals(WorkspaceWire.encode(expected), Json.parseToJsonElement(request.body.readUtf8()))
                }
                assertEquals(saved, phone.stores.base)
                phone.tasks.delete("new")
                val here = phone.stores.snapshot()
                receive(saved)
                server.enqueue(MockResponse().setResponseCode(404))
                val failure = runCatching { syncWorkspace(account, owner, phone.stores) }.exceptionOrNull()
                assertEquals(404, (failure as HarnessFailure).status)
                assertEquals(here, phone.stores.snapshot())
                assertEquals(saved, phone.stores.base)
                assertTrue(runCatching { syncWorkspace(account, owner.copy(sessionId = "expired"), phone.stores) }.isFailure)
                assertEquals(5, server.requestCount)
            }
        } finally { scope.cancel() }
    }
}
