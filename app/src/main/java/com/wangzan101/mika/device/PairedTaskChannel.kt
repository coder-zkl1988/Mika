package com.wangzan101.mika.device

import com.wangzan101.mika.IYoungApp
import com.wangzan101.mika.core.agent.TaskState
import com.wangzan101.mika.core.remote.RemoteTaskService
import com.wangzan101.mika.task.QuestionHandoff
import com.wangzan101.mika.task.TaskRun
import java.util.UUID
import kotlinx.coroutines.*
import kotlinx.coroutines.flow.*
import kotlinx.serialization.json.*

/** Lives for one approved task grant. Only DeviceLink can supply the authenticated owner and route. */
internal class PairedTaskChannel(
    private val app: IYoungApp,
    private val owner: String,
    parent: CoroutineScope,
    private val changed: (PairedTaskChannel) -> Unit,
) {
    private val scope = CoroutineScope(parent.coroutineContext + SupervisorJob(parent.coroutineContext[Job]))
    var revision: Long = 0
        private set
    val grant = UUID.randomUUID().toString()
    private data class Binding(val ref: String, var ready: Boolean = false, var accepted: String? = null)
    private val bindings = linkedMapOf<String, Binding>()
    private data class Receipt(val signature: String, val result: JsonObject)
    private val receipts = linkedMapOf<String, Receipt>()
    @Volatile private var closed = false

    private var sharing: TaskViewSource? = null
    private val viewing = kotlinx.coroutines.sync.Mutex()
    private var viewJob: Job? = null

    private fun closeView() {
        val old = sharing ?: return
        sharing = null
        if (app.deviceLink.workspaceView.value === old) app.deviceLink.workspaceView.value = null
        old.stop()
        viewJob?.cancel(); viewJob = null
    }

    private fun run(id: String): TaskRun? = app.taskState.runs.value.firstOrNull { it.mcpExternalId == id }

    fun close() {
        closed = true
        closeView()
        scope.cancel()
        releaseAll()
        bindings.clear()
        receipts.clear()
    }

    private fun watch(task: String, binding: Binding) {
        scope.launch {
            val active = withTimeoutOrNull(30_000) {
                app.taskState.runs.map { rows -> rows.firstOrNull { it.mcpExternalId == task } }.filterNotNull().first()
            }
            fun hint() {
                if (!closed && bindings[task] === binding) {
                    revision++
                    changed(this@PairedTaskChannel)
                }
            }
            if (active == null) { hint(); return@launch }
            // Do not stream model tokens, content, screenshots or polling results. Only phase transitions matter.
            active.state.map { state ->
                when (state) {
                    is TaskState.Terminal -> "terminal"
                    is TaskState.WaitingInput -> active.activeAsk?.askId.orEmpty() + state.desktopClaimed
                    else -> state.javaClass.name
                }
            }.distinctUntilChanged().first { phase ->
                hint()
                phase == "terminal"
            }
        }
    }

    fun releaseAll() {
        for ((task, binding) in bindings) run(task)?.questions?.disconnect(binding.ref)
    }

    fun heartbeat(frame: JsonObject) {
        if (closed || frame.field("grant_id") != grant) return
        val batch = frame["question_leases"] as? JsonArray ?: return
        if (batch.size > 16) return
        for (value in batch) {
            val row = value as? JsonObject ?: continue
            val task = row.field("task_id")
            val binding = bindings[task]?.takeIf { it.ready && it.ref == row.field("binding_ref") } ?: continue
            run(task)?.questions?.renew(row.field("interaction_id"), binding.ref,
                row.number("interaction_epoch") ?: continue, row.number("sequence") ?: continue)
        }
    }

    /** Keep request IDs separate from answer IDs. A retry only returns the original receipt. */
    suspend fun request(frame: JsonObject, budget: Long, direct: Boolean = false): JsonObject {
        val transportId = frame.field("id")
        fun reply(status: Int, body: JsonElement = JsonNull) = buildJsonObject {
            put("type", "desk.result"); put("id", transportId); put("status", status); put("body", body)
        }
        if (closed || !UUID_TEXT.matches(transportId)) return reply(403)
        val path = frame.field("path")
        val body = frame["body"] as? JsonObject
        if ("body" in frame && body == null) return reply(400)
        val start = path == "tasks" && body != null
        val id = if (start) body!!.field("request_id") else path.removePrefix("tasks/").substringBefore('/')
        val ref = frame.field("binding_ref")
        val bound = bindings[id]
        if ("binding_ref" in frame && (!UUID_TEXT.matches(ref) || frame.field("grant_id") != grant)) return reply(403)
        if (bound != null && ref.isNotEmpty() && ref != bound.ref) return reply(403)
        if (path == "tasks/$id/view") {
            if (!direct || !app.deviceLink.direct.value || bound == null || !bound.ready || bound.ref != ref ||
                body == null || frame.field("query").isNotEmpty()) return reply(403)
            if (!viewing.tryLock()) return reply(429)
            try {
                val active = run(id) ?: return reply(409)
                if (active.state.value is TaskState.Terminal || active.runId.value == null) return reply(409)
                val source = sharing ?: run {
                    if (body.field("action") != "join" || app.deviceLink.workspaceView.value != null ||
                        app.deviceLink.sharing.value || (!active.webOpen.value && active.displayId.value < 0) ||
                        (if (active.webOpen.value) active.frames.value else active.phoneFrames.value) == null) return reply(409)
                    TaskViewSource(app, active, false).also { created ->
                        sharing = created
                        app.deviceLink.workspaceView.value = created
                        viewJob = scope.launch {
                            while (isActive && created.workspaceActive()) delay(250)
                            if (sharing === created) closeView()
                        }
                    }
                }
                if (source.run !== active) return reply(409)
                val view = source.workspace(body)
                if (view.field("mode") == "ended") closeView()
                else if (closed || sharing !== source || !source.workspaceActive()) return reply(403)
                return reply(200, view)
            } catch (e: CancellationException) { throw e }
            catch (_: Exception) { closeView(); return reply(409) }
            finally { viewing.unlock() }
        }
        if ("/interaction/" in path) {
            val match = INTERACTION.matchEntire(path) ?: return reply(404)
            if (body == null || frame.field("query").isNotEmpty()) return reply(400)
            if (bound == null || !bound.ready || bound.ref != ref) return reply(403)
            val submission = body.field("submission_id")
            val ask = body.field("interaction_id")
            val epoch = body.number("interaction_epoch") ?: return reply(400)
            val op = match.groupValues[2]
            if (!UUID_TEXT.matches(submission) || !UUID_TEXT.matches(ask) || body.number("revision") != 1L ||
                body.keys != (if (op == "answer") FIELDS + "text" else FIELDS)) return reply(400)
            val signature = digest((path + "|" + ref + "|" + JsonObject(body.toSortedMap())).toByteArray())
            receipts[submission]?.let { receipt ->
                if (signature != receipt.signature) return reply(409)
                // An old claim must never look active after it has been reclaimed.
                if (op == "claim") {
                    val live = run(id)?.questions?.snapshot(ask, budget)
                    if (live == null || live.remaining == 0L || live.epoch != epoch + 1) return reply(409)
                    return reply(200, snapshot(live))
                }
                return reply(200, receipt.result)
            }
            val run = run(id) ?: return reply(409)
            if (run.activeAsk?.askId != ask || run.state.value !is TaskState.WaitingInput) return reply(409)
            val gate = run.questions
            val result = when (op) {
                "claim" -> snapshot(gate.claim(ask, ref, epoch, budget) ?: return reply(409))
                "answer" -> {
                    val text = body.field("text").trim()
                    if (text.isBlank() || text.length > RemoteTaskService.MAX_ANSWER) return reply(400)
                    if (!gate.take(ask, ref, epoch) || !run.answerFromChannel(text, ask)) return reply(409)
                    bound.accepted = submission
                    buildJsonObject { put("accepted", true); put("submission_id", submission) }
                }
                else -> {
                    if (!gate.release(ask, ref, epoch)) return reply(409)
                    buildJsonObject { put("released", true) }
                }
            }
            if (!closed) {
                if (receipts.size >= 128) receipts.remove(receipts.keys.first())
                receipts[submission] = Receipt(signature, result)
            }
            return reply(200, result)
        }
        // Ordinary answers remain available only to old, unbound tasks.
        if (bound != null && (path.endsWith("/answer") || (body != null && ref != bound.ref))) return reply(409)
        val creating = start && ref.isNotEmpty() && bound == null
        if (creating) {
            if (!UUID_TEXT.matches(id) || bindings.values.any { it.ref == ref }) return reply(409)
            if (bindings.size >= 256) {
                val finished = bindings.entries.firstOrNull { it.value.ready && run(it.key) == null } ?: return reply(429)
                bindings.remove(finished.key)
            }
            bindings[id] = Binding(ref)
        } else if (bound != null && !bound.ready) return reply(409)
        val result = try {
            withContext(Dispatchers.IO) {
                // Reusing an existing task must not grant a new conversation the right to claim it.
                if (creating && app.remoteTasks.scope("desktop:" + owner).get(id) != null) reply(409)
                else if (closed) reply(403) else app.mcp.desktopTasks.execute(frame, owner)
            }
        } catch (cancel: kotlinx.coroutines.CancellationException) { throw cancel }
        catch (_: Exception) { reply(503) }
        if (closed) return reply(403)
        val row = result["body"] as? JsonObject
        if (creating) {
            if (row?.field("task_id") != id || result.number("status") != 201L) bindings.remove(id)
            else bindings[id]?.let { it.ready = true; watch(id, it) }
        }
        if (path == "tasks" && body == null && row != null) {
            val list = row["tasks"] as? JsonArray ?: return result
            val tasks = JsonArray(list.map { element ->
                val item = element as? JsonObject ?: return@map element
                val public = item.toMutableMap()
                public.remove("interaction")
                if (bindings.containsKey(item.field("task_id"))) public["answerable"] = JsonPrimitive(false)
                JsonObject(public)
            })
            return reply(200, JsonObject(row + ("tasks" to tasks)))
        }
        if (row == null || row.field("task_id") != id) return result
        val access = bindings[id]?.takeIf { it.ready && it.ref == ref }
        val data = row.toMutableMap()
        val question = data.remove("interaction") as? JsonObject
        if (access != null) {
            val active = question?.field("id")?.let { run(id)?.questions?.snapshot(it, budget) }
            if (active != null) data["interaction"] = snapshot(active)
            access.accepted?.let { data["accepted_submission"] = JsonPrimitive(it) }
        }
        if (bindings.containsKey(id)) data["answerable"] = JsonPrimitive(false)
        return reply(result.number("status")?.toInt() ?: 503, JsonObject(data))
    }

    private fun snapshot(current: QuestionHandoff.Snapshot) = buildJsonObject {
        put("id", current.id); put("type", "question"); put("revision", 1)
        put("holder", if (current.remaining > 0) "desktop" else "phone")
        put("interaction_epoch", current.epoch); put("lease_ms", current.remaining); put("claimable", current.claimable)
    }

    private fun JsonObject.number(key: String) = (get(key) as? JsonPrimitive)?.takeUnless { it.isString }?.longOrNull

    private companion object {
        val UUID_TEXT = Regex("[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}")
        val INTERACTION = Regex("tasks/([0-9a-f-]{36})/interaction/(claim|answer|release)")
        val FIELDS = setOf("interaction_id", "interaction_epoch", "revision", "submission_id")
    }
}
