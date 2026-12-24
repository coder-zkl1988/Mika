package com.wangzan101.mika.task

/** One run, one current ordinary question. Only the task owner can return a live lease. */
internal class QuestionHandoff(
    private val lock: Any,
    private val now: () -> Long,
    private val changed: (held: Boolean) -> Unit,
) {
    data class Snapshot(val id: String, val epoch: Long, val remaining: Long, val claimable: Boolean)
    private var active: String? = null
    private var opened = 0L
    private var epoch = 0L
    private var holder: String? = null
    private var until = 0L
    private var sequence = 0L
    private var consumed = false

    /** Re-publishing the same question never extends its offer or clears the holder. */
    fun publish(id: String?): Boolean = synchronized(lock) {
        if (active != id) {
            active = id
            opened = now()
            epoch = 0L
            holder = null
            consumed = false
            sequence = 0L
        }
        holder != null || consumed
    }

    private fun expire(time: Long) {
        if (holder != null && time >= until) release()
    }

    private fun release() {
        holder = null
        epoch++
        changed(false)
    }

    fun snapshot(id: String, budget: Long): Snapshot? = synchronized(lock) {
        val time = now()
        expire(time)
        if (id != active || consumed) return null
        Snapshot(id, epoch, if (holder == null) 0 else until - time, epoch == 0L && time - opened < budget)
    }

    fun claim(id: String, binding: String, observed: Long, budget: Long): Snapshot? = synchronized(lock) {
        val current = snapshot(id, budget) ?: return null
        if (!current.claimable || observed != current.epoch || binding.isBlank()) return null
        holder = binding
        epoch++
        until = now() + LEASE_MS
        changed(true)
        snapshot(id, budget)
    }

    private fun owns(id: String, binding: String, expected: Long): Boolean {
        expire(now())
        return active == id && holder == binding && epoch == expected && !consumed
    }

    fun renew(id: String, binding: String, expected: Long, seq: Long): Boolean = synchronized(lock) {
        if (!owns(id, binding, expected) || seq <= sequence) return false
        sequence = seq
        until = now() + LEASE_MS
        true
    }

    fun release(id: String, binding: String, expected: Long): Boolean = synchronized(lock) {
        if (!owns(id, binding, expected)) return false
        release()
        true
    }

    fun reclaim(id: String, expected: Long): Boolean = synchronized(lock) {
        val binding = holder ?: return false
        release(id, binding, expected)
    }

    fun disconnect(binding: String) = synchronized(lock) {
        if (holder == binding) release()
    }

    /** Reserve the answer before handing it to RunInbox. Only its acknowledgement means success. */
    fun take(id: String, binding: String?, expected: Long? = null): Boolean = synchronized(lock) {
        expire(now())
        if (active != id || consumed) return false
        if (binding != null) {
            if (holder != binding || expected != epoch) return false
        } else if (holder != null || (expected != null && epoch != expected)) return false
        // Keep the old entry hidden while the inbox advances to its next state. Releasing it here
        // would briefly re-post an actionable notification for the question we just consumed.
        consumed = true
        holder = null
        epoch++
        true
    }

    companion object { const val LEASE_MS = 10_000L }
}
