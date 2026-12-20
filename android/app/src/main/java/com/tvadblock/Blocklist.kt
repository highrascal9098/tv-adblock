package com.tvadblock

import android.content.Context
import java.io.File
import java.util.Collections
import java.util.concurrent.atomic.AtomicReference

/**
 * Immutable domain set, swapped atomically when the list is (re)loaded.
 *
 * Matching walks the domain's parent labels, so an entry for "example.com"
 * also blocks "ads.example.com" without needing a rule per subdomain.
 */
object Blocklist {

    private val domains = AtomicReference<Set<String>>(emptySet())

    fun size(): Int = domains.get().size

    fun isBlocked(host: String): Boolean {
        val set = domains.get()
        if (set.isEmpty()) return false

        var name = host.lowercase()
        if (name.endsWith(".")) name = name.dropLast(1)

        while (true) {
            if (set.contains(name)) return true
            val dot = name.indexOf('.')
            if (dot < 0) return false
            name = name.substring(dot + 1)
        }
    }

    fun load(context: Context) {
        val set = HashSet<String>(1 shl 17)

        try {
            context.assets.open(SEED_ASSET).bufferedReader().useLines { lines ->
                lines.forEach { addLine(set, it) }
            }
        } catch (_: Exception) {
            // A missing seed list must never stop the service from starting.
        }

        val downloaded = File(context.filesDir, DOWNLOADED_FILE)
        if (downloaded.isFile) {
            try {
                downloaded.bufferedReader().useLines { lines ->
                    lines.forEach { addLine(set, it) }
                }
            } catch (_: Exception) {
                // Keep whatever was parsed before the error.
            }
        }

        domains.set(Collections.unmodifiableSet(set))
        Stats.blocklistSize = set.size
    }

    fun reload(context: Context) = load(context)

    /** Test seam: replace the active set from raw hosts-format lines. */
    internal fun loadLines(lines: Iterable<String>) {
        val set = HashSet<String>()
        lines.forEach { addLine(set, it) }
        domains.set(Collections.unmodifiableSet(set))
        Stats.blocklistSize = set.size
    }

    private fun addLine(set: MutableSet<String>, raw: String) {
        var line = raw.trim()
        if (line.isEmpty() || line.startsWith("#") || line.startsWith("//")) return

        val hash = line.indexOf('#')
        if (hash >= 0) line = line.substring(0, hash).trim()
        if (line.isEmpty()) return

        var host: String? = if (line.startsWith("||")) {
            // AdGuard-style rule: ||example.com^
            line.removePrefix("||").substringBefore('^')
        } else {
            val parts = line.split(WHITESPACE)
            when {
                parts.size >= 2 && parts[0] in IP_PREFIXES -> parts[1]
                parts.size == 1 -> parts[0]
                else -> null
            }
        }
        if (host == null) return

        host = host.lowercase().trimEnd('.')
        if (host.isEmpty() || host.length > 253) return
        if (!host.contains('.')) return
        if (host in IGNORED) return
        if (host.all { it.isLetterOrDigit() || it == '.' || it == '-' || it == '_' }) {
            set.add(host)
        }
    }

    private val WHITESPACE = Regex("\\s+")
    private val IP_PREFIXES = setOf("0.0.0.0", "127.0.0.1", "::1", "::")
    private val IGNORED = setOf("localhost", "localhost.localdomain", "0.0.0.0", "127.0.0.1")

    private const val SEED_ASSET = "blocklist_seed.txt"
    private const val DOWNLOADED_FILE = "downloaded_blocklist.txt"
}
