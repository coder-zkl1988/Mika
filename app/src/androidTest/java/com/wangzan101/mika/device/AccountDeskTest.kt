package com.wangzan101.mika.device

import android.content.ContextWrapper
import android.provider.Settings
import androidx.activity.ComponentActivity
import androidx.test.ext.junit.rules.ActivityScenarioRule
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import com.wangzan101.mika.DeviceTaskState
import com.wangzan101.mika.IYoungApp
import com.wangzan101.mika.enterprise.*
import com.wangzan101.mika.settings.KeystoreKeyCipher
import com.wangzan101.mika.settings.ProviderStore
import com.wangzan101.mika.task.ScriptedModel
import com.wangzan101.mika.task.TaskService
import com.wangzan101.mika.task.testTasks
import java.io.File
import java.util.UUID
import kotlinx.coroutines.*
import kotlinx.coroutines.flow.first
import okhttp3.OkHttpClient
import org.junit.Assert.*
import org.junit.Assume.assumeTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith

/** Opt-in paired test with a loopback Young Admin fixture. Does not read the app's signed-in session. */
@RunWith(AndroidJUnit4::class)
class AccountDeskTest {
    @get:Rule val foreground = ActivityScenarioRule(ComponentActivity::class.java)

    @Test fun firstLogin() {
        val args = InstrumentationRegistry.getArguments()
        val port = args.getString("fixturePort")?.toIntOrNull() ?: return assumeTrue(false)
        require(port in 1024..65535)
        val app = InstrumentationRegistry.getInstrumentation().targetContext.applicationContext as IYoungApp
        val tag = "directory-fixture-" + UUID.randomUUID()
        val root = File(app.cacheDir, tag).also { it.mkdirs() }
        val context = object : ContextWrapper(app) {
            override fun getSharedPreferences(name: String, mode: Int) = app.getSharedPreferences(tag + name, mode)
            override fun getNoBackupFilesDir() = root
        }
        val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)
        val origin = "http://127.0.0.1:$port"
        val cipher = KeystoreKeyCipher()
        val vault = HarnessVault(File(root, "vault"), cipher)
        val api = HarnessApi(OkHttpClient())
        val account = HarnessAccount(scope, ProviderStore(root, cipher), vault, api, origin = origin)
        val model = ScriptedModel().apply {
            intent = "ACT"
            feed("ask_user", """{"prompt":"Which format?","options":["Brief","Complete"]}""")
        }
        val env = testTasks
        val primary = env.modelFactory
        val light = env.lightModelFactory
        val vision = env.visionModelFactory
        var thread: String? = null
        check(!DeviceTaskState.busy.value)
        check(Settings.Global.getInt(app.contentResolver, "adb_wifi_enabled", 0) == 0)
        runBlocking(Dispatchers.Main) {
            val link = DeviceLink(context, account, scope)
            val directory = link.directory
            var registration: Job? = null
            try {
                env.modelFactory = { _, _ -> model }
                env.visionModelFactory = { _, _ -> null }
                env.lightModelFactory = { _, _ -> null }
                withContext(Dispatchers.IO) {
                    vault.save(HarnessSession(origin, "3", "7", "fixture", "fixture", "isolated-fixture", "unused",
                        Long.MAX_VALUE, Long.MAX_VALUE, tag))
                    account.restore()
                }
                val identity = withTimeout(5000) { requireNotNull(directory.ready.first { it != null }) }
                assertTrue(directory.visible.value)
                assertFalse(link.active.value)
                assertFalse(link.trusted.value)
                assertFalse(link.taskAccess.value)
                registration = scope.launch { directory.run(identity, true, link) }
                val invite = withTimeout(40000) { requireNotNull(directory.pending.first { it != null }) }
                check(!link.active.value && !link.taskAccess.value && link.session.value == null)
                directory.answer(invite, 2)
                withTimeout(24000) { link.taskAccess.first { it } }
                assertTrue(link.session.value?.connected == true)
                assertFalse(link.rememberedTasks.value)
                link.send("directory-ready")
                withContext(Dispatchers.IO) {
                    model.awaitCall()
                    thread = app.remoteTasks.list(50).single { it.goal == "Read fixture " + invite.code }.conversation
                    val answer = model.awaitCall()
                    assertTrue(answer.messages.any { it.parts.toString().contains("Brief") })
                    repeat(2) { model.answer("First login complete") }
                }
                withTimeout(24000) { while (link.session.value?.messages?.lastOrNull()?.text != "directory-complete") delay(100) }
                check(Settings.Global.getInt(app.contentResolver, "adb_wifi_enabled", 0) == 0)
            } finally {
                registration?.cancelAndJoin()
                link.disable()
                account.state.value.identity?.let { withTimeoutOrNull(3000) { directory.run(it, false, link) } }
                thread?.let { key -> DeviceTaskState.run(key)?.let { TaskService.cancel(app, it.key) } }
                env.modelFactory = primary
                env.visionModelFactory = vision
                env.lightModelFactory = light
                scope.cancel()
                withContext(Dispatchers.IO) {
                    thread?.let { app.conversations.delete(it) }
                    for (key in listOf("wandot-device-access", "wandot-discovery-v1")) app.deleteSharedPreferences(tag + key)
                    root.deleteRecursively()
                }
            }
        }
    }
}
