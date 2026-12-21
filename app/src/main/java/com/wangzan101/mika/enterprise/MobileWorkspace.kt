package com.wangzan101.mika.enterprise

import com.wangzan101.mika.core.learn.knowledge.FrontMatter
import com.wangzan101.mika.core.learn.memory.MemoryKind
import com.wangzan101.mika.core.learn.memory.MemoryStore
import com.wangzan101.mika.core.learn.skills.PersonalSkills
import com.wangzan101.mika.core.prompt.PersonaPrompt
import com.wangzan101.mika.core.prompt.PersonaStyle
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.*

@Serializable
internal data class WorkspaceSnapshot(val version: Int, val revision: Long, val data: WorkspaceData)

@Serializable
internal data class WorkspaceData(
    val memories: List<WorkspaceMemory>, val projects: List<WorkspaceProject>, val tasks: List<WorkspaceTask>,
    val skills: List<WorkspaceSkill>, val threads: List<WorkspaceThread>, val persona: WorkspacePersona? = null,
) {
    companion object { val Empty = WorkspaceData(emptyList(), emptyList(), emptyList(), emptyList(), emptyList()) }
}

internal interface WorkspaceEntry { val id: String }
@Serializable internal data class WorkspaceMemory(
    override val id: String, val kind: MemoryKind, val text: String, val pinned: Boolean,
    val createdAt: Long, val updatedAt: Long,
) : WorkspaceEntry
@Serializable internal data class WorkspaceProject(
    override val id: String, val name: String, val createdAt: Long, val updatedAt: Long,
) : WorkspaceEntry
@Serializable internal data class WorkspaceTask(
    override val id: String, val title: String, val text: String, val fillIn: Boolean,
) : WorkspaceEntry
@Serializable internal data class WorkspaceSkill(
    override val id: String, val markdown: String, val enabled: Boolean, val createdAt: Long,
) : WorkspaceEntry
@Serializable internal data class WorkspaceThread(
    override val id: String, val pinned: Boolean, val archived: Boolean, val projectID: String? = null,
) : WorkspaceEntry {
    val meaningful get() = pinned || archived || projectID != null
}
@Serializable internal data class WorkspacePersona(
    val nickname: String, val prompt: String, val base: PersonaStyle.Base, val emoji: PersonaStyle.Level,
    val length: PersonaStyle.Level, val progress: PersonaStyle.Level,
)

internal object WorkspaceWire {
    private val json = Json { encodeDefaults = true }
    private val id = Regex("[A-Za-z0-9_-]{1,64}")
    private val thread = Regex("[0-9a-f]{32}")
    private const val LIMIT = 3 * 1024 * 1024
    private val secret = Regex(
        """(?i)密码|密碼|口令|验证码|驗證碼|校验码|校驗碼|动态码|動態碼|安全码|安全碼|安全问题|安全問題|证件号|證件號|私钥|私鑰|密钥|金鑰|令牌|(?<![a-z])(?:pass(?:word|code|wd)|api[ _-]?key|bearer|secret|authorization|cvv|cvc|otp|pin|verification\s*code|one[- ]?time\s*code|security\s*(?:code|question)|access[ _-]?token)(?![a-z])|(?<![a-z])sk-[a-z0-9_-]{6,}|eyJ[\w-]+\.[\w-]+\.|(?:[0-9][ -]?){13,}"""
    )

    private val credential = Regex(
        """(?i)(?<![a-z])(?:sk-[a-z0-9_-]{6,}|AIza[\w-]{30,}|AQ\.[\w-]{20,}|gh[pousr]_[a-z0-9]{20,}|bearer\s+[a-z0-9._~+/=-]{4,}|eyJ[\w-]+\.[\w-]+\.|(?:api[ _-]?key|access[ _-]?token|password|secret)\s*[:=]\s*\S+)|(?:密码|密碼|验证码|驗證碼|动态码|動態碼)\s*[:：=是]?\s*\S{4,}"""
    )

    private fun shareable(text: String): Boolean {
        val normalized = java.text.Normalizer.normalize(text, java.text.Normalizer.Form.NFKC)
        return !credential.containsMatchIn(normalized)
    }

    // Apply the same conservative memory policy on both phones, including manual notes.
    fun privateNote(text: String) = !shareable(text) ||
        secret.containsMatchIn(java.text.Normalizer.normalize(text, java.text.Normalizer.Form.NFKC))

    fun decode(body: JsonObject): WorkspaceSnapshot {
        require(body.toString().toByteArray().size <= LIMIT)
        val snapshot = json.decodeFromJsonElement(WorkspaceSnapshot.serializer(), body)
        // The JSON decoder also accepts quoted numbers/booleans. Reject those before touching a store.
        val encoded = encode(snapshot)
        fun same(actual: JsonElement, expected: JsonElement): Boolean = when {
            actual is JsonObject && expected is JsonObject -> expected.all { (k, v) -> same(actual[k] ?: JsonNull, v) }
            actual is JsonArray && expected is JsonArray -> actual.size == expected.size && actual.indices.all { same(actual[it], expected[it]) }
            else -> actual == expected
        }
        require(same(body, encoded))
        return snapshot
    }

    fun encode(snapshot: WorkspaceSnapshot): JsonObject {
        require(snapshot.version == 1 && snapshot.revision >= 0)
        val body = json.encodeToJsonElement(WorkspaceSnapshot.serializer(), snapshot).jsonObject
        require(body.toString().toByteArray().size <= LIMIT)
        fun checkRows(rows: List<WorkspaceEntry>, max: Int, pattern: Regex = id) {
            require(rows.size <= max && rows.all { pattern.matches(it.id) } && rows.distinctBy { it.id }.size == rows.size)
        }
        fun String.valid(max: Int) = isNotBlank() && codePointCount(0, length) <= max && shareable(this)
        with(snapshot.data) {
            checkRows(memories, 500); checkRows(projects, 500); checkRows(tasks, 50)
            checkRows(skills, 256); checkRows(threads, 4096, thread)
            memories.forEach {
                require(it.text.isNotBlank() && it.text.codePointCount(0, it.text.length) <= MemoryStore.MAX_MANUAL_CONTENT && !privateNote(it.text))
                require(it.createdAt >= 0 && it.updatedAt >= 0)
            }
            projects.forEach { require(it.name.length <= 80 && it.name.valid(80) && it.createdAt >= 0 && it.updatedAt >= 0) }
            tasks.forEach { require(it.title.valid(500) && it.text.valid(8000)) }
            skills.forEach { require(portable(it.id, it.markdown) && it.createdAt >= 0) }
            val ids = projects.mapTo(hashSetOf()) { it.id }
            threads.forEach { require(it.meaningful && (it.projectID == null || it.projectID in ids)) }
            persona?.let {
                require(it.prompt.length <= PersonaPrompt.MAX_PROMPT_CHARS && PersonaPrompt.nicknameAccepted(it.nickname))
                require(it.nickname.codePointCount(0, it.nickname.length) <= PersonaPrompt.MAX_NICKNAME)
                require(shareable(it.nickname) && shareable(it.prompt))
            }
        }
        return body
    }

    fun portable(name: String, markdown: String): Boolean {
        if (name.length > 64 || !PersonalSkills.NAME.matches(name) || markdown.toByteArray().size > 256 * 1024) return false
        val (meta, body) = FrontMatter.parse(markdown)
        return meta["name"] == name && body.isNotBlank() && shareable(markdown)
    }
}

/** A concurrent deletion takes precedence. In-flight edits are newer than our request, not conflicts. */
internal fun mergeWorkspace(base: WorkspaceData, local: WorkspaceData, remote: WorkspaceData, inFlight: Boolean = false): WorkspaceData {
    fun <T> select(before: T?, here: T?, there: T?): T? = when {
        here == before -> there
        inFlight || there == before -> here
        here == null || there == null -> null
        else -> there
    }
    fun <T : WorkspaceEntry> rows(before: List<T>, here: List<T>, there: List<T>, ordered: Boolean = false): List<T> {
        val b = before.associateBy { it.id }; val l = here.associateBy { it.id }; val r = there.associateBy { it.id }
        val order = if (ordered && b.keys.toList() != l.keys.toList()) l.keys + r.keys else r.keys + l.keys
        return order.mapNotNull { select(b[it], l[it], r[it]) }
    }
    val projects = rows(base.projects, local.projects, remote.projects)
    val ids = projects.mapTo(hashSetOf()) { it.id }
    val threads = rows(base.threads, local.threads, remote.threads).mapNotNull { row ->
        row.copy(projectID = row.projectID?.takeIf(ids::contains)).takeIf { it.meaningful }
    }
    return WorkspaceData(rows(base.memories, local.memories, remote.memories), projects,
        rows(base.tasks, local.tasks, remote.tasks, ordered = true), rows(base.skills, local.skills, remote.skills),
        threads, select(base.persona, local.persona, remote.persona))
}

internal class WorkspaceHttp(private val account: HarnessAccount, private val owner: HarnessIdentity) {
    suspend fun request(post: WorkspaceSnapshot?): Pair<WorkspaceSnapshot, Boolean> = account.authorized(owner) { session ->
        val response = account.api.request(session.origin, "/mobile-workspace", session.access, post?.let(WorkspaceWire::encode))
        val conflict = if (post == null) false else when (response.string("status")) {
            "saved" -> false
            "conflict" -> true
            else -> invalid()
        }
        val body = if (post == null) response else JsonObject(response - "status")
        val current = WorkspaceWire.decode(body)
        if (post != null && (current.revision <= post.revision || (!conflict && post.data != current.data))) invalid()
        current to conflict
    }
}

/** GET before any write. A conflict carries the current document; never apply a losing response. */
internal suspend fun syncWorkspace(account: HarnessAccount, owner: HarnessIdentity, stores: WorkspaceStores): Boolean {
    val http = WorkspaceHttp(account, owner)
    val base = stores.base
    val local = stores.snapshot()
    var remote = http.request(null).first
    if (base != null && (remote.revision < base.revision || remote.revision == base.revision && remote != base)) invalid()
    repeat(3) {
        val merged = mergeWorkspace(base?.data ?: WorkspaceData.Empty, local, remote.data)
        stores.checkTarget(merged)
        if (merged != remote.data) {
            val (snapshot, conflict) = http.request(remote.copy(data = merged))
            remote = snapshot
            if (conflict) return@repeat
        }
        return account.whileCurrent(owner) { stores.acknowledge(local, remote) }
    }
    throw HarnessFailure(HarnessIssue.Server)
}
