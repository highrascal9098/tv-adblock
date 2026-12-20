package org.tvshortcuts

import android.content.Context
import android.content.Intent
import android.net.Uri

/**
 * Config format, one per line:
 *   200 = app:in.startv.hotstar
 *   201 = app:com.etvwin.androidtv
 *   202 = app:com.first.pkg,com.fallback.pkg            (tries each package in order)
 *   203 = uri:https://example.com/show/123|com.some.app (optional |package)
 *   204 = macro:com.etvwin.androidtv>>Serial Name>>Episode 1  (created by 999 record mode)
 *   # comment
 */
object Shortcuts {
    const val DEFAULT = """# number = target   (type the number on the remote to launch)
200 = app:in.startv.hotstar
201 = app:com.etvwin.androidtv
# To make 201 open one specific serial inside ETV Win, use record mode:
#   press 999, type 201, open the serial on TV, press 999 again.
# Or, if ETV Win gives you a deep link for that serial, replace the line with:
# 201 = uri:etvwin://show/YOUR_SERIAL_ID|com.etvwin.androidtv
"""
    private const val PREF = "p"
    private const val KEY = "cfg"

    fun raw(c: Context): String = c.getSharedPreferences(PREF, 0).getString(KEY, DEFAULT)!!

    fun save(c: Context, s: String) = c.getSharedPreferences(PREF, 0).edit().putString(KEY, s).apply()

    fun put(c: Context, id: String, target: String) {
        val kept = raw(c).lines().filter { it.substringBefore("=").trim() != id }
        save(c, (kept + "$id = $target").joinToString("\n"))
    }

    fun map(c: Context): Map<String, String> = raw(c).lines().map { it.trim() }
        .filter { it.isNotEmpty() && !it.startsWith("#") && "=" in it }
        .associate { it.substringBefore("=").trim() to it.substringAfter("=").trim() }

    fun launch(c: Context, target: String): Boolean {
        if (target.startsWith("app:")) {
            val packages = target.removePrefix("app:").split(",").map { it.trim() }.filter { it.isNotEmpty() }
            for (pkg in packages) {
                val i = c.packageManager.getLeanbackLaunchIntentForPackage(pkg)
                    ?: c.packageManager.getLaunchIntentForPackage(pkg)
                    ?: continue
                try {
                    i.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                    c.startActivity(i)
                    return true
                } catch (e: Exception) {
                    // try the next fallback package, if any
                }
            }
            return false
        }
        val i: Intent? = if (target.startsWith("uri:")) {
            val body = target.removePrefix("uri:")
            Intent(Intent.ACTION_VIEW, Uri.parse(body.substringBefore("|").trim())).also {
                if ("|" in body) it.setPackage(body.substringAfter("|").trim())
            }
        } else null
        return try {
            i?.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)?.let { c.startActivity(it); true } ?: false
        } catch (e: Exception) {
            false
        }
    }
}
