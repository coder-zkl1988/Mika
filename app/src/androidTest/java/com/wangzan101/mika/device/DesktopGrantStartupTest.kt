package com.wangzan101.mika.device

import android.content.Context
import android.content.ContextWrapper
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import com.wangzan101.mika.enterprise.*
import com.wangzan101.mika.settings.KeystoreKeyCipher
import com.wangzan101.mika.settings.ProviderStore
import java.io.File
import java.io.IOException
import java.util.UUID
import kotlinx.coroutines.*
import kotlinx.coroutines.flow.first
import okhttp3.OkHttpClient
import org.junit.Assert.*
import org.junit.Test
import org.junit.runner.RunWith

/** Isolated account and preferences, no cloud endpoint or paired desktop. */
@RunWith(AndroidJUnit4::class)
class DesktopGrantStartupTest {
    @Test fun identityAvailableOnStartup() = exercise(loginFirst = true)
    @Test fun identityRestoredAfterStartup() = exercise(loginFirst = false)
    @Test fun staleLoginIsDiscarded() = exercise(loginFirst = true, stale = true)

    @Test fun rememberOnPairedDesktop() {
        val args = InstrumentationRegistry.getArguments()
        val stage = args.getString("trustStage")
        org.junit.Assume.assumeTrue(stage == "first" || stage == "second")
        val desk = requireNotNull(DesktopAddress.parse(requireNotNull(args.getString("deskAddress"))))
        val address = if (args.getString("deskReverse") == "true") desk.copy(host = "127.0.0.1") else desk
        exercise(loginFirst = false, stage = stage, address = address)
    }

    private fun exercise(loginFirst: Boolean, stale: Boolean = false, stage: String? = null,
        address: DesktopAddress? = null) = runBlocking<Unit> {
        val app = InstrumentationRegistry.getInstrumentation().targetContext
        val tag = "grant-fixture-" + (address?.pin ?: UUID.randomUUID().toString())
        val root = File(app.cacheDir, tag).also { it.mkdirs() }
        val context = object : ContextWrapper(app) {
            override fun getSharedPreferences(name: String, mode: Int) = app.getSharedPreferences(tag + name, mode)
            override fun getNoBackupFilesDir() = root
        }
        val prefs = context.getSharedPreferences("wandot-device-access", Context.MODE_PRIVATE)
        val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)
        val origin = "https://fixture.invalid"
        val login = HarnessSession(origin, "tenant", "user", "sample", "sample", "dummy", "dummy",
            Long.MAX_VALUE, Long.MAX_VALUE, tag)
        val cipher = KeystoreKeyCipher()
        val vault = HarnessVault(File(root, "vault"), cipher)
        val api = HarnessApi(OkHttpClient.Builder().addInterceptor { throw IOException("offline") }.build())
        val account = HarnessAccount(scope, ProviderStore(root, cipher), vault, api, origin = origin)
        val pin = "1".repeat(64)
        val saved = if (stale) "previous" else tag
        val key = requireNotNull(DesktopTaskGrant.key(origin + ":" + login.owner, saved, pin, "2".repeat(64)))
        try {
            vault.save(login)
            if (loginFirst) account.restore()
            if (stage == null) assertTrue(prefs.edit().putString("tasks:" + pin, key).putString("resume", digest(saved.toByteArray()))
                .putBoolean("remote", false).commit())
            val link = withContext(Dispatchers.Main) { DeviceLink(context, account, scope) }
            try {
                if (!loginFirst) account.restore()
                withTimeout(6000) { link.signedIn.first { it } }
                if (address != null) {
                    withContext(Dispatchers.Main) {
                        if (stage == "first") {
                            assertFalse(link.active.value)
                            link.allowRemote(false)
                            link.enable()
                        } else {
                            assertTrue(link.active.value)
                            assertFalse(link.remoteAccess.value)
                        }
                        link.connect(address)
                        withTimeout(15000) {
                            link.session.first { it != null }
                            if (stage == "first") link.approve()
                            link.direct.first { it }
                            if (stage == "first") {
                                link.trustRequested.first { it }
                                link.confirmTrust(true)
                                link.trusted.first { it }
                                assertFalse(link.taskAccess.value)
                                link.allowTasks(true)
                                link.rememberTasks(true)
                            } else {
                                link.taskAccess.first { it }
                            }
                            assertTrue(link.rememberedTasks.value)
                            assertFalse(link.sharing.value)
                            link.send("grant-verified")
                            if (stage == "second") {
                                link.trusted.first { !it }
                                assertFalse(link.taskAccess.value)
                                assertFalse(prefs.contains("resume"))
                            } else link.session.first { it?.outbound == null }
                        }
                    }
                    return@runBlocking
                }
                withContext(Dispatchers.Main) {
                    assertEquals(!stale, prefs.contains("resume"))
                    assertEquals(!stale, prefs.getString("tasks:" + pin, null) == key)
                    assertEquals(!stale, link.active.value)
                    assertFalse(link.taskAccess.value)
                    assertFalse(link.sharing.value)
                    if (!stale) assertFalse(link.remoteAccess.value)
                }
            } finally { withContext(Dispatchers.Main) { if (stage == "first") link.stopConnections() else link.disable() } }
            assertFalse(prefs.contains("resume"))
            assertFalse(prefs.contains("tasks:" + pin))
        } finally {
            scope.cancel()
            if (stage != "first") {
                app.deleteSharedPreferences(tag + "wandot-device-access")
                root.deleteRecursively()
            }
        }
    }
}
