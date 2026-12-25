package com.wangzan101.mika.cap.phone.a11y

import com.wangzan101.mika.core.model.takeWhole
import android.content.Context
import com.wangzan101.mika.cap.phone.PhoneServices
import com.wangzan101.mika.core.device.shell.HelperRestart
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.withTimeoutOrNull

internal enum class PhoneMode { Auto, Foreground, Enhanced }

internal fun PhoneMode.useForeground(ready: Boolean, paired: Boolean, enhanced: Boolean): Boolean = when (this) {
    PhoneMode.Foreground -> true
    PhoneMode.Enhanced -> false
    PhoneMode.Auto -> !ready && !paired && !enhanced
}

/** Per-process, single occupied main display. Never restore an in-flight consent after process death. */
internal class ForegroundAccess(context: Context) {
    private val prefs = context.getSharedPreferences("wandot-phone-mode", Context.MODE_PRIVATE)
    val mode = MutableStateFlow(PhoneMode.entries.find { it.name == prefs.getString("mode", "") } ?: PhoneMode.Auto)
    class Request(val owner: String, val label: String, val target: String) {
        val reply = CompletableDeferred<Boolean>()
    }
    val request = MutableStateFlow<Request?>(null)
    private var owner: String? = null
    fun select(value: PhoneMode) {
        prefs.edit().putString("mode", value.name).apply(); mode.value = value
    }
    fun preferred(services: PhoneServices): Boolean {
        val control = services.shellControl
        return mode.value.useForeground(services.hub.shell.value != null, control.paired,
            control.rootStart || control.shizukuStart || control.restart == HelperRestart.UsbCommand || control.restart == HelperRestart.LocalPort)
    }
    @Synchronized fun claim(key: String): Boolean {
        if (owner != null && owner != key) return false
        owner = key
        return true
    }
    @Synchronized fun owns(key: String) = owner == key
    @Synchronized fun release(key: String) {
        if (owner != key) return
        owner = null
        request.value?.takeIf { it.owner == key }?.reply?.complete(false)
        request.value = null
    }
    suspend fun ask(key: String, task: String, pkg: String): Boolean {
        val row = Request(key, task.takeWhole(240), pkg)
        if (!owns(key) || !request.compareAndSet(null, row)) return false
        return try {
            withTimeoutOrNull(90000) { row.reply.await() } == true && owns(key)
        } finally { request.compareAndSet(row, null) }
    }
}
