package com.wangzan101.mika.device

/** A preference alone cannot authenticate the peer. The live session must have resumed over pinned LAN. */
internal object DesktopTaskGrant {
    private val hex = Regex("[0-9a-f]{64}")

    fun key(scope: String, login: String?, pin: String, owner: String): String? {
        if (login.isNullOrBlank() || scope == "guest" || !hex.matches(pin) || !hex.matches(owner)) return null
        return digest(listOf("tasks-v1", scope, login, pin, owner).joinToString("|").toByteArray())
    }

    fun restore(saved: String?, current: String?, resumed: Boolean, lan: Boolean, connected: Boolean) =
        current != null && current == saved && resumed && lan && connected
}
