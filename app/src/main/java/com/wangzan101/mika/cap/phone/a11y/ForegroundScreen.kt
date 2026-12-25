package com.wangzan101.mika.cap.phone.a11y

import com.wangzan101.mika.core.model.takeWhole
import android.accessibilityservice.AccessibilityService
import android.app.KeyguardManager
import android.content.Context
import android.content.Intent
import android.graphics.Path
import android.graphics.PixelFormat
import android.os.Bundle
import android.view.Display
import android.view.Gravity
import android.view.KeyEvent
import android.view.MotionEvent
import android.view.WindowManager
import android.view.accessibility.AccessibilityNodeInfo
import android.view.accessibility.AccessibilityWindowInfo
import android.widget.Button
import com.wangzan101.mika.R
import com.wangzan101.mika.core.device.access.AppAccessPolicy
import com.wangzan101.mika.core.screen.uistate.ActionResult
import com.wangzan101.mika.core.screen.uistate.ScreenPort
import com.wangzan101.mika.core.screen.uistate.ScreenSnapshot
import kotlinx.coroutines.*

/** One explicitly approved app per run. No shell, clipboard, raw images, system UI or automatic unlock. */
internal class ForegroundScreen(
    private val context: Context,
    override val appAccess: AppAccessPolicy,
    private val access: ForegroundAccess,
    private val key: String,
    private val goal: String,
    private val apps: suspend () -> List<Pair<String, String>>,
    private val cancel: () -> Unit,
) : ScreenPort {
    private val guard = context.getSystemService(KeyguardManager::class.java)
    private var service: ScreenAccessibility? = null
    private var target: String? = null
    private var stop: Button? = null
    internal var lastBlock = ""
        private set
    private var serial = ""
    private var lastHash: Long? = null
    @Volatile private var ended = false
    private val unavailable = ActionResult.Failed("foreground_unavailable", "Stop and ask the phone owner to open the permitted app.")
    private val stale = ActionResult.Failed("ref_expired")

    override suspend fun listApps() = apps()
    override suspend fun screenshotPng(): ByteArray? = null
    override suspend fun isProtected() = read() == null
    override suspend fun ensureDisplay() = if (ended) unavailable else ActionResult.Ok()
    fun packages(): List<String?> = service?.let { MainScreenCapture.sourcePackages(it, true)?.toList() ?: listOf(null) }.orEmpty()

    private fun problem(): String = when {
        ended -> "stopped:" + lastBlock.takeWhole(20)
        !access.owns(key) -> "other_session"
        guard.isDeviceLocked -> "locked"
        ScreenAccessibility.instance.value !== service -> "service_changed"
        stop?.isAttachedToWindow != true -> "missing_stop"
        else -> "blocked"
    }
    private fun valid(): Boolean {
        val svc = service ?: return false
        val pkg = target ?: return false
        return !ended && access.owns(key) && !guard.isDeviceLocked && ScreenAccessibility.instance.value === svc &&
            appAccess.current().denial(pkg) == null && stop?.isAttachedToWindow == true
    }

    private fun blocked(code: String): ScreenRead? { lastBlock = code; return null }
    private fun read(): ScreenRead? {
        if (!valid()) return blocked(problem())
        val windows = service?.windowsOn(Display.DEFAULT_DISPLAY) ?: return null
        val apps = windows.filter { it.type == AccessibilityWindowInfo.TYPE_APPLICATION }
        if (apps.isEmpty()) return blocked("missing_window")
        if (apps.any { it.root?.packageName?.toString()?.let { pkg -> pkg != target } == true }) return blocked("package_changed")
        if (apps.any { it.root?.packageName == null }) return blocked("missing_window")
        if (apps.none { it.isActive || it.isFocused }) return blocked("focus")
        if (windows.any { it.type == AccessibilityWindowInfo.TYPE_SYSTEM && (it.isFocused || it.isActive) }) return blocked("system")
        val metrics = context.resources.displayMetrics
        val result = ScreenReader.read(apps, metrics.widthPixels, metrics.heightPixels)
        if (result.passwordField) return blocked("protected")
        if (result.topPackage != target) return blocked("root")
        if (!valid()) return blocked(problem())
        lastBlock = ""
        return result
    }
    private suspend fun stableRead(): ScreenRead? {
        repeat(4) {
            read()?.let { return it }
            if (lastBlock != "missing_window" && lastBlock != "root") return null
            delay(75)
        }
        return read()
    }

    private fun halt() {
        if (ended) return
        ended = true
        cancel()
    }
    fun close() {
        ended = true
        stop?.let { button -> runCatching { button.context.getSystemService(WindowManager::class.java).removeViewImmediate(button) } }
        stop = null; service = null; access.release(key)
    }
    private fun installStop(svc: ScreenAccessibility) {
        val params = WindowManager.LayoutParams(WindowManager.LayoutParams.WRAP_CONTENT, WindowManager.LayoutParams.WRAP_CONTENT,
            WindowManager.LayoutParams.TYPE_ACCESSIBILITY_OVERLAY,
            WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or WindowManager.LayoutParams.FLAG_NOT_TOUCH_MODAL or
                WindowManager.LayoutParams.FLAG_WATCH_OUTSIDE_TOUCH or WindowManager.LayoutParams.FLAG_SECURE,
            PixelFormat.TRANSLUCENT).apply { gravity = Gravity.TOP or Gravity.END }
        val button = Button(svc).apply {
            setText(R.string.workspace_stop)
            var reason = "stop_button"
            setOnClickListener { lastBlock = reason; halt() }
            setOnTouchListener { view, event ->
                // Button handles normal taps and accessibility clicks. Only outside touches need forwarding.
                if (event.actionMasked != MotionEvent.ACTION_OUTSIDE || event.isSelfInput()) return@setOnTouchListener false
                reason = if (event.deviceId > 0) "local_touch" else "virtual_touch"
                view.performClick()
            }
        }
        svc.getSystemService(WindowManager::class.java).addView(button, params)
        stop = button
    }

    override suspend fun openApp(packageName: String, cold: Boolean): ActionResult {
        if (ended || guard.isDeviceLocked || packageName == context.packageName || packageName == "com.android.settings" ||
            appAccess.current().denial(packageName) != null || apps().none { it.first == packageName }) return unavailable
        if (target != null) return if (packageName == target && read() != null) ActionResult.Ok(false) else unavailable
        val intent = context.packageManager.getLaunchIntentForPackage(packageName) ?: return unavailable
        if (!access.ask(key, goal, packageName)) { ended = true; return unavailable }
        val svc = ScreenAccessibility.instance.value ?: return unavailable
        val launched = withContext(Dispatchers.Main.immediate) {
            if (guard.isDeviceLocked || !access.owns(key) || appAccess.current().denial(packageName) != null) return@withContext false
            target = packageName; service = svc
            runCatching {
                installStop(svc)
                svc.startActivity(intent.setPackage(packageName).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
            }.isSuccess
        }
        if (launched) repeat(24) {
            delay(125)
            if (read() != null) return ActionResult.Ok(changed = true, appSwitched = packageName)
        }
        halt(); return unavailable
    }

    override suspend fun snapshot(): ScreenSnapshot {
        val tree = stableRead()
        if (tree == null && target != null) halt()
        serial = snapshotId()
        lastHash = tree?.hash
        val m = context.resources.displayMetrics
        return ScreenSnapshot(serial, tree?.topPackage, tree?.entries?.map { it.element }.orEmpty(), m.widthPixels, m.heightPixels,
            protected = tree == null, hasWindow = tree != null, windows = tree?.windows.orEmpty())
    }
    override suspend fun peek(): ScreenSnapshot {
        val previous = serial; val hash = lastHash
        return snapshot().also { serial = previous; lastHash = hash }
    }
    private suspend fun change(id: String?, op: suspend (ScreenRead) -> Boolean): ActionResult {
        currentCoroutineContext().ensureActive()
        if (id != null && id != serial) return stale
        val before = stableRead() ?: return unavailable.also { halt() }
        if (id != null && (id != serial || before.hash != lastHash)) return stale
        if (lastHash != null && before.hash != lastHash) return stale
        lastHash = null; serial = ""
        val issued = op(before)
        if (ended) return unavailable
        delay(190)
        val after = stableRead() ?: return unavailable.also { halt() }
        return if (issued) ActionResult.Ok(changed = after.hash != before.hash, settled = true)
            else ActionResult.Failed("unconfirmed", "Read the current screen. Do not repeat an uncertain action.")
    }
    private fun ScreenRead.node(ref: String) = entries.firstOrNull { it.element.ref == ref }?.node
        ?.takeIf { it.isVisibleToUser && !it.isPassword && it.isEnabled && it.packageName?.toString() == target && it.refresh() }
    override suspend fun tapRef(ref: String, snapshotId: String) = change(snapshotId) { tree ->
        val node = tree.node(ref) ?: return@change false
        val clickable = node.selfAndAncestors(4).firstOrNull { it.isClickable && it.isEnabled && it.packageName?.toString() == target }
        clickable?.injectClick(Display.DEFAULT_DISPLAY) ?: false
    }
    private suspend fun gesture(x: Int, y: Int, x2: Int, y2: Int, duration: Long): Boolean {
        val svc = service ?: return false
        val metrics = context.resources.displayMetrics
        val windows = svc.windowsOn(Display.DEFAULT_DISPLAY)
        if (listOf(x to y, x2 to y2).any { (a, b) ->
            a !in 0 until metrics.widthPixels || b !in 0 until metrics.heightPixels || windows.firstOrNull { win ->
                android.graphics.Rect().also(win::getBoundsInScreen).contains(a, b)
            }?.let { it.type == AccessibilityWindowInfo.TYPE_APPLICATION && it.root?.packageName?.toString() == target } != true
        } || !valid()) return false
        val path = Path().apply { moveTo(x.toFloat(), y.toFloat()); if (x != x2 || y != y2) lineTo(x2.toFloat(), y2.toFloat()) }
        return SelfInputWindow.main.during(Display.DEFAULT_DISPLAY) {
            svc.gesture(Display.DEFAULT_DISPLAY, path, duration.coerceIn(50, 1200))
        }
    }
    override suspend fun tapXY(x: Int, y: Int) = change(null) { gesture(x, y, x, y, 65) }
    override suspend fun swipe(x1: Int, y1: Int, x2: Int, y2: Int, durationMs: Long) = change(null) { gesture(x1, y1, x2, y2, durationMs) }
    override suspend fun scroll(ref: String?, snapshotId: String?, down: Boolean) = change(snapshotId) { tree ->
        val node = if (ref != null) tree.node(ref)?.selfAndAncestors(5)?.firstOrNull { it.isScrollable }
            else tree.entries.firstOrNull { it.node.isScrollable }?.let { tree.node(it.element.ref) }
        val action = if (down) AccessibilityNodeInfo.ACTION_SCROLL_FORWARD else AccessibilityNodeInfo.ACTION_SCROLL_BACKWARD
        node?.takeIf { it.packageName?.toString() == target }?.injectClick(Display.DEFAULT_DISPLAY, action) ?: false
    }
    override suspend fun typeText(ref: String?, snapshotId: String?, text: String) = change(snapshotId) { tree ->
        val field = ref?.let { tree.node(it) } ?: if (ref == null) tree.entries.firstOrNull { it.node.isFocused && it.node.isEditable }
            ?.let { tree.node(it.element.ref) } else null
        if (field == null || !field.isEditable || field.isPassword || text.length > 4096) return@change false
        val intended = (if (text.isEmpty() || field.isShowingHintText) "" else field.text?.toString().orEmpty()) + text
        val sent = SelfInputWindow.main.during(Display.DEFAULT_DISPLAY) {
            field.performAction(AccessibilityNodeInfo.ACTION_SET_TEXT, Bundle().apply {
                putCharSequence(AccessibilityNodeInfo.ACTION_ARGUMENT_SET_TEXT_CHARSEQUENCE, intended)
            })
        }
        if (!sent) return@change false
        delay(80)
        field.refresh() && !field.isPassword && field.text?.toString().orEmpty() == intended
    }
    override suspend fun clearText(ref: String?, snapshotId: String?) = typeText(ref, snapshotId, "")
    override suspend fun back() = change(null) { service?.performGlobalAction(AccessibilityService.GLOBAL_ACTION_BACK) ?: false }
    override suspend fun pressKey(keyCode: Int) = if (keyCode == KeyEvent.KEYCODE_BACK) back() else ActionResult.Failed("unsupported")
    override suspend fun waitStable(timeoutMs: Long): Boolean {
        val first = read() ?: return false
        delay(timeoutMs.coerceIn(0, 250))
        return read()?.hash == first.hash
    }
}
