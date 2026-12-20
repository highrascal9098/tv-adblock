package com.tvadblock

import android.content.Context
import java.io.File
import java.net.HttpURLConnection
import java.net.URL

/**
 * Downloads a hosts-format blocklist and swaps it in atomically.
 *
 * Default source is Steven Black's unified hosts list, which is the same
 * base list most Pi-hole and Blokada installs use.
 */
object BlocklistUpdater {
    const val DEFAULT_URL = "https://raw.githubusercontent.com/StevenBlack/hosts/master/hosts"

    @Volatile
    var updating: Boolean = false
        private set

    fun update(context: Context, url: String = DEFAULT_URL, onDone: (Boolean, String) -> Unit) {
        if (updating) {
            onDone(false, "An update is already running")
            return
        }
        updating = true

        val appContext = context.applicationContext
        Thread {
            var ok = false
            var message = "Unknown error"
            try {
                val connection = (URL(url).openConnection() as HttpURLConnection).apply {
                    connectTimeout = 15_000
                    readTimeout = 30_000
                    instanceFollowRedirects = true
                    setRequestProperty("User-Agent", "TVAdBlock/1.0")
                }
                try {
                    val code = connection.responseCode
                    if (code !in 200..299) throw IllegalStateException("HTTP $code")

                    val tmp = File(appContext.filesDir, "downloaded_blocklist.tmp")
                    connection.inputStream.use { input ->
                        tmp.outputStream().use { output -> input.copyTo(output) }
                    }
                    if (tmp.length() < 10_000L) {
                        throw IllegalStateException("Downloaded file is too small (${tmp.length()} bytes)")
                    }

                    val dest = File(appContext.filesDir, "downloaded_blocklist.txt")
                    if (dest.exists() && !dest.delete()) {
                        throw IllegalStateException("Could not replace the old list")
                    }
                    if (!tmp.renameTo(dest)) {
                        tmp.copyTo(dest, overwrite = true)
                        tmp.delete()
                    }

                    Blocklist.reload(appContext)
                    Stats.lastUpdate = System.currentTimeMillis()
                    ok = true
                    message = "Loaded ${Blocklist.size()} domains"
                } finally {
                    connection.disconnect()
                }
            } catch (t: Throwable) {
                message = t.message ?: t.javaClass.simpleName
            } finally {
                updating = false
            }
            onDone(ok, message)
        }.start()
    }
}
