package org.tvshortcuts

import android.accessibilityservice.AccessibilityService
import android.os.Handler
import android.os.Looper
import android.view.KeyEvent
import android.view.accessibility.AccessibilityEvent
import android.view.accessibility.AccessibilityNodeInfo
import android.widget.Toast
import android.widget.TextView
import android.view.View
import android.view.Gravity
import android.view.WindowManager
import android.graphics.Color
import android.graphics.PixelFormat

/**
 * Press 999 on the remote = start/stop recording.
 *  1) 999  -> type the shortcut number to save (e.g. 201)
 *  2) Use the app normally (open show, press OK on items)
 *  3) 999 again -> saved. Typing 201 now replays it.
 */
class KeyService : AccessibilityService() {
    private val h = Handler(Looper.getMainLooper())
    private val buf = StringBuilder()
    private val fire = Runnable { onDigits() }
    private var awaitingId = false
    private var recId: String? = null
    private var recPkg: String? = null
    private val steps = mutableListOf<String>()
    private var play = listOf<String>(); private var pi = 0; private var tries = 0

    private fun say(m: String) = Toast.makeText(this, m, Toast.LENGTH_LONG).show()

    // ---------- recording ----------
    override fun onAccessibilityEvent(e: AccessibilityEvent?) {
        if (e == null || recId == null) return
        val pkg = e.packageName?.toString() ?: return
        if (pkg == packageName || pkg.contains("systemui") || pkg.contains("launcher")) return
        if (recPkg == null) recPkg = pkg
        if (pkg != recPkg) return
        if (e.eventType == AccessibilityEvent.TYPE_VIEW_CLICKED) {
            val l = label(e.source, 0).replace(">>", " ").replace("\n", " ").trim()
            if (l.isNotEmpty()) steps.add(l)
        }
    }

    private fun label(n: AccessibilityNodeInfo?, d: Int): String {
        if (n == null || d > 4) return ""
        (n.text ?: n.contentDescription)?.toString()?.takeIf { it.isNotBlank() }?.let { return it }
        for (i in 0 until n.childCount) label(n.getChild(i), d + 1).takeIf { it.isNotEmpty() }?.let { return it }
        return ""
    }

    private fun stopRecording() {
        val id = recId ?: return
        if (recPkg != null) {
            Shortcuts.put(this, id, "macro:" + recPkg + steps.joinToString("") { ">>$it" })
            say("Saved $id: ${steps.size} steps")
        } else say("Nothing recorded")
        recId = null; recPkg = null; steps.clear()
    }

    // ---------- keys ----------
    override fun onKeyEvent(ev: KeyEvent): Boolean {
        if (overlay != null) {
            if (ev.action == KeyEvent.ACTION_DOWN) when (ev.keyCode) {
                KeyEvent.KEYCODE_DPAD_DOWN -> move(1)
                KeyEvent.KEYCODE_DPAD_UP -> move(-1)
                KeyEvent.KEYCODE_DPAD_CENTER, KeyEvent.KEYCODE_ENTER -> {
                    val t = listKeys.getOrNull(sel)?.let { Shortcuts.map(this)[it] }
                    hideList(); t?.let { run(it) }
                }
                else -> hideList()
            }
            return true
        }
        if (ev.keyCode == KeyEvent.KEYCODE_INFO || ev.keyCode == KeyEvent.KEYCODE_POUND) {
            if (ev.action == KeyEvent.ACTION_DOWN) showList(); return true
        }
        val d = digit(ev.keyCode) ?: return false
        val keys: Set<String> = when {
            awaitingId -> setOf()
            recId != null -> setOf("999")
            else -> Shortcuts.map(this).keys + "999" + "998"
        }
        val next = buf.toString() + d
        if (!awaitingId && keys.none { it.startsWith(next) }) { reset(); return false }
        if (ev.action == KeyEvent.ACTION_DOWN && ev.repeatCount == 0) {
            buf.append(d); h.removeCallbacks(fire)
            val exact = keys.contains(buf.toString()) && keys.none { it.length > buf.length && it.startsWith(buf) }
            if (exact) onDigits() else h.postDelayed(fire, 1500)
        }
        return true
    }

    private fun onDigits() {
        val code = buf.toString(); reset()
        when {
            awaitingId -> { awaitingId = false; recId = code; say("Recording $code. Use the app, then press 999 to stop") }
            code == "998" -> showList()
            code == "999" && recId != null -> stopRecording()
            code == "999" -> { awaitingId = true; say("Type the shortcut number to record, e.g. 201") }
            else -> Shortcuts.map(this)[code]?.let { run(it) }
        }
    }

    // ---------- playback ----------
    private fun run(t: String) {
        if (!t.startsWith("macro:")) {
            if (!Shortcuts.launch(this, t)) say("Could not open ${describe(t)}")
            return
        }
        val parts = t.removePrefix("macro:").split(">>")
        if (!Shortcuts.launch(this, "app:" + parts[0])) {
            say("Could not open ${appName(parts[0])}")
            return
        }
        play = parts.drop(1); pi = 0; tries = 0
        h.removeCallbacks(stepRun); h.postDelayed(stepRun, 3000)
    }

    private val stepRun = object : Runnable {
        override fun run() {
            if (pi >= play.size) return
            val root = rootInActiveWindow
            val node = root?.findAccessibilityNodeInfosByText(play[pi])?.firstOrNull()
            if (node != null) {
                var n: AccessibilityNodeInfo? = node
                while (n != null && !n.isClickable) n = n.parent
                (n ?: node).performAction(AccessibilityNodeInfo.ACTION_CLICK)
                pi++; tries = 0; h.postDelayed(this, 1800)
            } else if (++tries > 25) {
                say("Could not find '${play[pi]}'"); pi = play.size
            } else {
                if (tries % 3 == 0) scroll(root)
                h.postDelayed(this, 800)
            }
        }
    }

    private fun scroll(n: AccessibilityNodeInfo?) {
        if (n == null) return
        if (n.isScrollable && n.performAction(AccessibilityNodeInfo.ACTION_SCROLL_FORWARD)) return
        for (i in 0 until n.childCount) scroll(n.getChild(i))
    }

    // ---------- shortcut list overlay ----------
    private var overlay: View? = null
    private val hide = Runnable { hideList() }

    private var rows = listOf<TextView>()
    private var listKeys = listOf<String>()
    private var sel = 0

    private fun showList() {
        val m = Shortcuts.map(this)
        listKeys = m.keys.sortedWith(compareBy({ it.length }, { it })); sel = 0
        fun tv(t: String, size: Float) = TextView(this).apply {
            text = t; textSize = size; setTextColor(Color.WHITE); setPadding(30, 16, 30, 16)
        }
        val box = android.widget.LinearLayout(this).apply {
            orientation = android.widget.LinearLayout.VERTICAL
            setBackgroundColor(0xF2000000.toInt()); setPadding(50, 40, 50, 40)
            addView(tv("Your shortcuts", 24f))
        }
        rows = listKeys.map { k -> tv("$k  →  ${describe(m[k]!!)}", 22f).also { box.addView(it) } }
        if (rows.isEmpty()) box.addView(tv("No shortcuts yet. Press 999 to record one.", 20f))
        box.addView(tv("Up/Down choose  ·  OK open  ·  other key closes", 16f))
        paint()
        val lp = WindowManager.LayoutParams(WindowManager.LayoutParams.WRAP_CONTENT, WindowManager.LayoutParams.WRAP_CONTENT,
            WindowManager.LayoutParams.TYPE_ACCESSIBILITY_OVERLAY,
            WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or WindowManager.LayoutParams.FLAG_NOT_TOUCHABLE,
            PixelFormat.TRANSLUCENT).apply { gravity = Gravity.CENTER }
        (getSystemService(WINDOW_SERVICE) as WindowManager).addView(box, lp)
        overlay = box; h.postDelayed(hide, 15000)
    }

    private fun move(d: Int) {
        if (rows.isEmpty()) return
        sel = (sel + d + rows.size) % rows.size; paint()
        h.removeCallbacks(hide); h.postDelayed(hide, 15000)
    }

    private fun paint() = rows.forEachIndexed { i, r -> r.setBackgroundColor(if (i == sel) 0xFF1E88E5.toInt() else 0) }

    private fun hideList() {
        h.removeCallbacks(hide)
        overlay?.let { (getSystemService(WINDOW_SERVICE) as WindowManager).removeView(it) }
        overlay = null; rows = listOf()
    }

    private fun appName(pkg: String) = try {
        packageManager.getApplicationLabel(packageManager.getApplicationInfo(pkg, 0)).toString()
    } catch (e: Exception) { pkg }

    private fun describe(t: String): String = when {
        t.startsWith("app:") -> appName(t.removePrefix("app:").trim())
        t.startsWith("macro:") -> t.removePrefix("macro:").split(">>").let { p -> (listOf(appName(p[0])) + p.drop(1)).joinToString(" › ") }
        else -> t.removePrefix("uri:")
    }

    override fun onInterrupt() {}
    private fun reset() { buf.clear(); h.removeCallbacks(fire) }
    private fun digit(k: Int): Char? = when {
        k in KeyEvent.KEYCODE_0..KeyEvent.KEYCODE_9 -> '0' + (k - KeyEvent.KEYCODE_0)
        k in KeyEvent.KEYCODE_NUMPAD_0..KeyEvent.KEYCODE_NUMPAD_9 -> '0' + (k - KeyEvent.KEYCODE_NUMPAD_0)
        else -> null
    }
}
