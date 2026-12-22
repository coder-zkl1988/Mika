package com.wangzan101.mika.device

import android.content.Context
import com.wangzan101.mika.core.workspace.AtomicFiles
import com.wangzan101.mika.settings.KeystoreKeyCipher
import java.io.File
import kotlinx.serialization.json.*

/** The resume secret goes only over a LAN session pinned to the saved desktop. */
internal class TrustedDesktop(context: Context) {
    private val directory = File(context.noBackupFilesDir, "trusted-desktops")
    private val cipher = KeystoreKeyCipher("wandot-desktop-trust")
    private fun file(account: String, pin: String) = File(directory, digest((account + ":" + pin).toByteArray()))
    fun read(account: String, pin: String): JsonObject? = runCatching {
        val item = file(account, pin)
        if (!item.isFile) return null
        Json.parseToJsonElement(cipher.decrypt(item.readBytes()).decodeToString()).jsonObject
    }.getOrNull()
    fun save(account: String, pin: String, row: JsonObject) = runCatching {
        directory.mkdirs()
        AtomicFiles.write(file(account, pin), cipher.encrypt(row.toString().toByteArray()), durable = true)
    }.isSuccess
    fun forget(account: String, pin: String) = file(account, pin).let { !it.exists() || it.delete() }
}
