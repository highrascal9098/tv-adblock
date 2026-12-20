package com.tvadblock

import java.util.concurrent.atomic.AtomicLong

/**
 * Process-wide state shared between the VPN service and the UI.
 *
 * The service writes from worker threads, so every field the UI reads is
 * volatile or atomic.
 */
object Stats {
    @Volatile var running: Boolean = false
    @Volatile var lastError: String? = null
    @Volatile var blocklistSize: Int = 0
    @Volatile var lastUpdate: Long = 0L
    @Volatile var lastBlocked: String? = null

    val queries = AtomicLong()
    val blocked = AtomicLong()

    fun resetCounters() {
        queries.set(0)
        blocked.set(0)
        lastBlocked = null
    }
}
