package com.wangzan101.mika.device

import com.wangzan101.mika.core.model.takeWhole
import android.content.Context
import android.os.Build
import android.os.SystemClock
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.res.stringResource
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.repeatOnLifecycle
import com.wangzan101.mika.R
import com.wangzan101.mika.cap.phone.a11y.SelfInputWindow
import com.wangzan101.mika.ui.components.IYoungDialog
import com.wangzan101.mika.enterprise.HarnessAccount
import com.wangzan101.mika.enterprise.HarnessIdentity
import com.wangzan101.mika.enterprise.HarnessFailure
import com.wangzan101.mika.enterprise.number
import com.wangzan101.mika.enterprise.obj
import java.security.SecureRandom
import kotlinx.coroutines.*
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.first
import kotlinx.serialization.json.*

internal data class DesktopInvitation(val id: String, val name: String, val pin: String, val ticket: String, val expires: Long) {
    val code get() = digest("$pin:$ticket".toByteArray()).takeWhole(8).uppercase()
    fun matches(frame: JsonObject, now: Long) = now < expires && frame.field("pin") == pin && frame.field("ticket") == ticket

    companion object {
        fun read(frame: JsonObject, now: Long): DesktopInvitation? {
            val data = frame.obj("invitation") ?: return null
            val ttl = frame.number("ttl")?.takeIf { it in 1..60 } ?: return null
            val name = data.field("name").takeIf { it.isNotBlank() && it.length <= 80 && it.none(Char::isISOControl) } ?: return null
            if (listOf("id", "pin", "ticket").any { !Regex("[0-9a-f]{64}").matches(data.field(it)) }) return null
            return DesktopInvitation(data.field("id"), name, data.field("pin"), data.field("ticket"), now + ttl * 1000)
        }
    }
}

/** Foreground presence is independent of DeviceLink's LAN listeners and remote task permissions. */
internal class AccountDiscovery(private val context: Context, private val account: HarnessAccount) {
    private val prefs = context.getSharedPreferences("wandot-discovery-v1", Context.MODE_PRIVATE)
    private var identity: HarnessIdentity? = null
    private var lease = ""
    private var foregroundEpoch = 0L
    private var device = ""
    private var approval: Pair<DesktopInvitation, Boolean>? = null
    private val decision = MutableStateFlow<Pair<String, Int>?>(null)
    val pending = MutableStateFlow<DesktopInvitation?>(null)
    val ready = MutableStateFlow<HarnessIdentity?>(null)
    val visible = MutableStateFlow(false)
    val online = MutableStateFlow(false)

    private fun token() = digest(ByteArray(32).also { SecureRandom().nextBytes(it) })
    fun reset(id: HarnessIdentity?) {
        identity = id
        pending.value = null; decision.value = null; approval = null; online.value = false
        lease = token()
        device = id?.let { prefs.getString("id:" + it.owner, null) ?: token().also { key -> prefs.edit().putString("id:" + id.owner, key).apply() } }.orEmpty()
        visible.value = id != null && prefs.getBoolean("visible:" + id.owner, true)
        ready.value = id
    }
    fun visibility(value: Boolean) {
        val id = identity ?: return
        prefs.edit().putBoolean("visible:" + id.owner, value).apply()
        visible.value = value
        if (!value) { pending.value = null; approval = null; online.value = false }
    }
    fun answer(invite: DesktopInvitation, choice: Int) {
        if (pending.value?.id == invite.id && SystemClock.elapsedRealtime() < invite.expires) {
            decision.value = invite.id to choice
            pending.value = null
        }
    }
    fun accepted(frame: JsonObject): Boolean = approval?.first?.matches(frame, SystemClock.elapsedRealtime()) == true
    fun granted(peer: DeviceSession): Boolean {
        val (invitation, tasks) = approval ?: return false
        if (!peer.connected) return false
        approval = null
        return tasks && peer.ticket == invitation.ticket && peer.pin == invitation.pin && SystemClock.elapsedRealtime() < invitation.expires
    }
    fun clearApproval() { approval = null }
    suspend fun run(id: HarnessIdentity, discoverable: Boolean, link: DeviceLink) {
        if (identity != id) return
        val current = lease
        val epoch = ++foregroundEpoch
        val instance = device
        suspend fun send(action: String, invite: DesktopInvitation? = null): JsonObject {
            val body = buildJsonObject {
                put("operation", action); put("instance", instance); put("lease", current)
                put("name", Build.MODEL.takeWhole(70).ifBlank { "Android" }); put("platform", "android")
                put("busy", link.session.value != null)
                if (invite != null) put("invitation", invite.id)
                if (action == "accept") put("relay", link.relayId)
            }
            check(current == lease && epoch == foregroundEpoch && identity == id)
            val result = account.authorized(id) { s -> account.api.request(s.origin, "/mobile/presence", s.access, body) }
            currentCoroutineContext().ensureActive()
            check(current == lease && epoch == foregroundEpoch && identity == id)
            return result
        }
        if (!discoverable) {
            try { send("hide") } catch (e: CancellationException) { throw e } catch (_: Exception) { /* TTL clears lost connections. */ }
            return
        }
        var register = true
        var backoff = 4000L
        try {
            while (currentCoroutineContext().isActive && identity == id && epoch == foregroundEpoch && visible.value) {
                try {
                    val response = send(if (register) "register" else "beat")
                    if (!register && response.field("state") == "missing") {
                        register = true
                        continue
                    }
                    register = false
                    if (response.field("state") !in listOf("online", "pending")) return
                    online.value = true; backoff = 4000L
                    val invite = DesktopInvitation.read(response, SystemClock.elapsedRealtime())
                    if (invite != null && link.session.value == null) {
                        decision.value = null
                        pending.value = invite
                        val action = withTimeoutOrNull((invite.expires - SystemClock.elapsedRealtime()).coerceIn(1, 25000)) {
                            decision.first { it?.first == invite.id }?.second
                        }
                        if (action == null) continue
                        if (action == 0 || link.session.value != null) { send("decline", invite); continue }
                        if (!link.remoteAccess.value) link.allowRemote(true)
                        link.enable()
                        val ready = withTimeoutOrNull(12000L) { link.cloud.first { it } } == true
                        if (!ready || identity != id || link.session.value != null || !visible.value || SystemClock.elapsedRealtime() >= invite.expires) {
                            send("decline", invite); continue
                        }
                        approval = invite to (action == 2)
                        // Socket.send acknowledges a local enqueue. Registration at the service may still be in flight.
                        val deadline = minOf(invite.expires, SystemClock.elapsedRealtime() + 4500L)
                        while (true) {
                            if (!visible.value || identity != id || epoch != foregroundEpoch || !link.cloud.value ||
                                SystemClock.elapsedRealtime() >= deadline) { approval = null; break }
                            try {
                                if (send("accept", invite).field("state") != "accepted") approval = null
                                break
                            } catch (e: HarnessFailure) {
                                if (e.status != 409) throw e
                                delay(250)
                            }
                        }
                    } else { pending.value = null; delay(12000) }
                } catch (e: CancellationException) { throw e }
                catch (e: Exception) {
                    if (e is HarnessFailure && e.status == 404) return
                    online.value = false; pending.value = null; approval = null
                    delay(backoff); backoff = minOf(60000, backoff * 2)
                }
            }
        } finally {
            if (current == lease && epoch == foregroundEpoch) {
                online.value = false
                pending.value = null
                decision.value = null
                approval = null
            }
        }
    }
}

@Composable
internal fun AccountDiscoveryBanner(link: DeviceLink, identity: HarnessIdentity) {
    val directory = link.directory
    val ready by directory.ready.collectAsState()
    if (ready != identity) return
    val visible by directory.visible.collectAsState()
    val invitation by directory.pending.collectAsState()
    val lifecycle = LocalLifecycleOwner.current.lifecycle
    LaunchedEffect(identity, visible, lifecycle) {
        lifecycle.repeatOnLifecycle(Lifecycle.State.RESUMED) { directory.run(identity, visible, link) }
    }
    val row = invitation ?: return
    IYoungDialog(onDismissRequest = { directory.answer(row, 0) },
        title = { Text(stringResource(R.string.workspace_invitation, row.name)) },
        text = { Text(stringResource(R.string.workspace_invitation_scope, row.code)) },
        actions = {
            androidx.compose.foundation.layout.Column {
                TextButton({ if (!SelfInputWindow.main.blocksConfirmation()) directory.answer(row, 2) }) {
                    Text(stringResource(R.string.workspace_accept_tasks))
                }
                TextButton({ if (!SelfInputWindow.main.blocksConfirmation()) directory.answer(row, 1) }) {
                    Text(stringResource(R.string.workspace_accept))
                }
                TextButton({ directory.answer(row, 0) }) { Text(stringResource(R.string.workspace_decline)) }
            }
        })
}
