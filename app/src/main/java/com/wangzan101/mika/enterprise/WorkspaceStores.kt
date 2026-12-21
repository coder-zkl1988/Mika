package com.wangzan101.mika.enterprise

import com.wangzan101.mika.IYoungApp
import com.wangzan101.mika.chat.Project
import com.wangzan101.mika.chat.ProjectStore
import com.wangzan101.mika.chat.WorkspaceResolver
import com.wangzan101.mika.core.learn.memory.*
import com.wangzan101.mika.core.learn.skills.PersonalSkill
import com.wangzan101.mika.core.learn.skills.SkillStatus
import com.wangzan101.mika.core.prompt.PersonaStyle
import com.wangzan101.mika.core.workspace.AtomicFiles
import com.wangzan101.mika.memory.MemoryRuntime
import com.wangzan101.mika.settings.*
import com.wangzan101.mika.skills.PersonalSkillFiles
import java.io.File
import kotlinx.coroutines.flow.*
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json

/** One set of native stores per account. The guest retains the original paths and is never replicated. */
internal class PhoneWorkspace(private val app: IYoungApp, val owner: String?) {
    val root = if (owner == null) app.filesDir else File(app.noBackupFilesDir, "iyoung/workspaces/$owner")
    val memory by lazy { MemoryRuntime(app, root) }
    // Personal providers and non-chat runs cannot insert extracted notes into the cloud workspace.
    val privateMemory by lazy { if (owner == null) memory else MemoryRuntime(app, File(root, "local")) }
    val projects by lazy { ProjectStore(File(root, "projects")) }
    val resolver by lazy { WorkspaceResolver(app.conversations, projects) }
    val projectDeleter by lazy { app.projectDeleterFor(projects) }
    private val terminal = lazy { com.wangzan101.mika.terminal.TerminalHub(app, app.conversations, projects) }
    val terminals by terminal
    fun closeTerminals() { if (terminal.isInitialized()) terminals.closeAll() }
    val personas by lazy { PersonaStore(File(root, "settings")) }
    val tasks by lazy { RecommendedTaskStore(File(root, RecommendedTaskStore.FILE), account = owner != null) }
    val stores by lazy {
        check(owner != null)
        val notice = memory.file().brokenNotice
        WorkspaceStores(root, KeystoreKeyCipher("iyoung-workspace"), memory.store(), memory.skills(),
            projects, personas, tasks) { notice.value != null }
    }
}

/** Only metadata for the cloud-only transcript viewer is stored here, alongside the acknowledged base. */
@Serializable
private data class WorkspaceIndex(val base: WorkspaceSnapshot?, val threads: List<WorkspaceThread>)

internal class WorkspaceStores(
    root: File, private val key: KeyCipher, private val memory: MemoryStore, private val skills: PersonalSkillFiles,
    val projects: ProjectStore, private val personas: PersonaStore, private val tasks: RecommendedTaskStore,
    private val brokenMemory: () -> Boolean = { false },
) {
    private val file = File(root, "replica.bin")
    private val json = Json { encodeDefaults = true }
    private var index = if (file.exists()) json.decodeFromString(WorkspaceIndex.serializer(), key.decrypt(file.readBytes()).decodeToString())
        else WorkspaceIndex(null, emptyList())
    private val metadata = MutableStateFlow(index.threads)
    val threads = metadata.asStateFlow()
    val base get() = synchronized(this) { index.base }
    val changes get() = merge(memory.items.drop(1), projects.projects.drop(1), tasks.tasks.drop(1),
        skills.changes.drop(1), personas.personas.drop(1), personas.activeId.drop(1), threads.drop(1))

    init {
        index.base?.let(WorkspaceWire::encode)
        tasks.ensureLoaded { emptyList() }
    }

    private fun save(next: WorkspaceIndex) {
        if (next == index) return
        file.parentFile?.mkdirs()
        check(AtomicFiles.write(file, key.encrypt(json.encodeToString(WorkspaceIndex.serializer(), next).toByteArray()), durable = true))
        index = next
        metadata.value = next.threads
    }

    @Synchronized fun edit(id: String, change: (WorkspaceThread) -> WorkspaceThread) {
        val row = change(index.threads.find { it.id == id } ?: WorkspaceThread(id, false, false))
        require(row.id == id && id.matches(Regex("[0-9a-f]{32}")))
        val next = index.threads.filterNot { it.id == id } + listOfNotNull(row.takeIf { it.meaningful })
        require(next.size <= 4096)
        save(index.copy(threads = next))
    }

    /** Consistent read and compare/apply across native stores. Never hold these locks over HTTP. */
    @Synchronized private fun <T> locked(block: () -> T): T = memory.withItemsLocked {
        synchronized(skills) { synchronized(projects) { synchronized(personas) { synchronized(tasks) { block() } } } }
    }

    private fun PersonalSkill.portable() = status != SkillStatus.pending && !standardImport &&
        skills.textOnly(name) && WorkspaceWire.portable(name, markdown)

    private fun read(): WorkspaceData {
        check(memory.reloadIfNeeded() && !brokenMemory() && !projects.unreadable && !personas.unreadable && tasks.ready)
        val groups = projects.projects.value.map { WorkspaceProject(it.remoteId ?: it.id, it.name, it.createdAt, it.updatedAt) }
        val groupIds = groups.mapTo(hashSetOf()) { it.id }
        return WorkspaceData(
            memories = memory.items.value.filter { it.status == MemoryStatus.active && !WorkspaceWire.privateNote(it.content) }
                .map { WorkspaceMemory(it.id, it.kind, it.content, it.pinned, it.createdAt, it.updatedAt) },
            projects = groups,
            tasks = tasks.tasks.value.map { WorkspaceTask(it.id, it.title, it.prompt, it.fillIn) },
            skills = skills.list().filter { it.portable() }.map { WorkspaceSkill(it.name, it.markdown, it.status != SkillStatus.suspended, it.createdAt) },
            threads = index.threads.mapNotNull { row ->
                row.copy(projectID = row.projectID?.takeIf(groupIds::contains)).takeIf { it.meaningful }
            },
            persona = personas.active()?.takeUnless { it.nickname.isBlank() && it.prompt.isBlank() && it.style.isDefault }
                ?.let { WorkspacePersona(it.nickname, it.prompt, it.style.base, it.style.emoji, it.style.length, it.style.progress) },
        )
    }

    fun snapshot() = locked { read() }

    /** Preflight native capacity and collisions with private rows before posting or applying a response. */
    fun checkTarget(target: WorkspaceData) = locked {
        val hidden = memory.items.value.filter { it.status != MemoryStatus.active || WorkspaceWire.privateNote(it.content) }
        check(hidden.size + target.memories.size <= memory.limit && hidden.none { h -> target.memories.any { it.id == h.id } })
        check(target.persona == null || personas.active() != null || personas.personas.value.size < PersonaStore.MAX_PERSONAS)
        target.skills.forEach { row -> check(skills.get(row.id)?.portable() != false) }
    }

    fun acknowledge(sent: WorkspaceData, accepted: WorkspaceSnapshot): Boolean = locked {
        val here = read()
        val next = mergeWorkspace(sent, here, accepted.data, inFlight = true)
        WorkspaceWire.encode(accepted.copy(data = next))
        checkTarget(next)
        val oldMemory = memory.items.value
        val oldGroups = projects.projects.value
        val oldTasks = tasks.tasks.value
        val oldSkills = skills.list().filter { it.portable() }.associateBy { it.name }
        val oldPersona = personas.active()
        val before = oldMemory.associateBy { it.id }
        val portableIds = here.memories.mapTo(hashSetOf()) { it.id }
        val notes = next.memories.map { m ->
            val existing = before[m.id]
            if (existing != null && existing.content == m.text && existing.kind == m.kind)
                existing.copy(pinned = m.pinned, createdAt = m.createdAt, updatedAt = m.updatedAt)
            else MemoryItem(m.id, m.kind, m.text, emptyList(), MemorySource("manual", atMs = m.createdAt),
                MemoryStatus.active, m.pinned, m.createdAt, m.updatedAt)
        } + oldMemory.filterNot { it.id in portableIds }
        val byRemote = oldGroups.associateBy { it.remoteId ?: it.id }
        val groups = next.projects.map { p ->
            val group = byRemote[p.id] ?: Project(name = p.name, remoteId = p.id)
            group.copy(name = p.name, createdAt = p.createdAt, updatedAt = p.updatedAt)
        }
        val updatedSkills = next.skills.associate { row ->
            val prior = oldSkills[row.id]?.takeIf { it.markdown == row.markdown }
            val status = if (!row.enabled) SkillStatus.suspended else if (prior?.status == SkillStatus.active) SkillStatus.active else SkillStatus.trial
            row.id to (prior?.copy(status = status, createdAt = row.createdAt) ?: PersonalSkill(row.id, row.markdown, status,
                null, null, row.createdAt, emptyList(), source = PersonalSkill.SOURCE_USER))
        }
        val changed = (oldSkills.keys + updatedSkills.keys).filter { oldSkills[it] != updatedSkills[it] }
        fun writeSkills(rows: Map<String, PersonalSkill>) = changed.forEach { name ->
            rows[name]?.let(skills::put) ?: skills.remove(name)
            check(skills.get(name) == rows[name])
        }
        try {
            if (here.memories != next.memories) memory.replaceActive(notes)
            projects.replaceGroups(groups)
            tasks.replaceSaved(next.tasks.map { RecommendedTask(it.id, it.title, it.text, it.fillIn) })
            writeSkills(updatedSkills)
            if (here.persona != next.persona) {
                val persona = next.persona
                if (persona == null) check(personas.setActive(null)) else personas.replaceActive(persona.nickname, persona.prompt,
                    PersonaStyle(persona.base, persona.emoji, persona.length, persona.progress))
            }
            save(WorkspaceIndex(accepted, next.threads))
        } catch (failure: Exception) {
            // Atomic native files are independent. Restore committed stores if a later write failed.
            fun undo(action: () -> Unit) { runCatching(action).exceptionOrNull()?.let(failure::addSuppressed) }
            undo { memory.replaceActive(oldMemory) }
            undo { projects.replaceGroups(oldGroups) }
            undo { tasks.replaceSaved(oldTasks) }
            undo { writeSkills(oldSkills) }
            undo {
                if (oldPersona == null) personas.active()?.let { check(personas.delete(it.id)) }
                else { personas.update(oldPersona).getOrThrow(); check(personas.setActive(oldPersona.id)) }
            }
            throw failure
        }
        next != accepted.data
    }
}
