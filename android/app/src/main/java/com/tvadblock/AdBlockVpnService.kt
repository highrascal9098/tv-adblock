package com.tvadblock

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Intent
import android.net.VpnService
import android.os.Build
import android.os.ParcelFileDescriptor
import java.io.FileInputStream
import java.io.FileOutputStream
import java.net.DatagramPacket
import java.net.DatagramSocket
import java.net.InetAddress
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors

/**
 * DNS-only local VPN.
 *
 * Instead of routing all traffic (which would require a full TCP/IP stack),
 * this only advertises a virtual resolver and routes that single address into
 * the tunnel. Android sends every app's DNS lookups there; blocked names get
 * NXDOMAIN, everything else is relayed to a real upstream resolver.
 */
class AdBlockVpnService : VpnService() {

    companion object {
        const val ACTION_START = "com.tvadblock.action.START"
        const val ACTION_STOP = "com.tvadblock.action.STOP"

        private const val CHANNEL_ID = "vpn_status"
        private const val NOTIFICATION_ID = 1001
        private const val DNS_SERVER = "10.111.222.2"
        private val UPSTREAMS = arrayOf("1.1.1.1", "9.9.9.9", "8.8.8.8")

        private const val RCODE_SERVFAIL = 2
        private const val RCODE_NXDOMAIN = 3
    }

    private var tunnel: ParcelFileDescriptor? = null
    private var input: FileInputStream? = null
    private var output: FileOutputStream? = null
    private var worker: Thread? = null
    private var pool: ExecutorService? = null

    @Volatile
    private var running = false

    @Volatile
    private var cleanedUp = false

    private val writeLock = Any()

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_STOP -> {
                cleanup()
                stopSelf()
            }
            else -> {
                startForegroundCompat()
                if (!running) startTunnel()
            }
        }
        return START_NOT_STICKY
    }

    private fun startTunnel() {
        try {
            val builder = Builder()
                .setSession("TV AdBlock")
                .addAddress("10.111.222.1", 30)
                .addDnsServer(DNS_SERVER)
                .addRoute(DNS_SERVER, 32)
                .setMtu(1500)

            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                builder.setMetered(false)
            }

            val descriptor = builder.establish()
                ?: throw IllegalStateException("Android did not allow the VPN to start")

            tunnel = descriptor
            input = FileInputStream(descriptor.fileDescriptor)
            output = FileOutputStream(descriptor.fileDescriptor)
            pool = Executors.newFixedThreadPool(8)

            cleanedUp = false
            running = true
            Stats.running = true
            Stats.lastError = null
            Blocklist.load(this)

            worker = Thread { readLoop() }.also { it.start() }
        } catch (t: Throwable) {
            Stats.running = false
            Stats.lastError = t.message ?: t.javaClass.simpleName
            cleanup()
            stopSelf()
        }
    }

    private fun readLoop() {
        val stream = input ?: return
        val executor = pool ?: return
        val buffer = ByteArray(32767)

        while (running) {
            val length = try {
                stream.read(buffer)
            } catch (_: Exception) {
                if (!running) break
                Thread.sleep(20)
                continue
            }
            if (length <= 0) continue

            val packet = buffer.copyOf(length)
            executor.execute { handlePacket(packet) }
        }
    }

    private fun handlePacket(packet: ByteArray) {
        val parsed = Ipv4.parse(packet) ?: return
        val udp = parsed.udp ?: return
        if (udp.dstPort != 53) return

        val query = Dns.parseQuery(udp.payload) ?: return
        Stats.queries.incrementAndGet()

        if (query.name.isNotEmpty() && Blocklist.isBlocked(query.name)) {
            Stats.blocked.incrementAndGet()
            Stats.lastBlocked = query.name
            send(parsed, udp.srcPort, Dns.buildErrorResponse(udp.payload, query.questionEnd, RCODE_NXDOMAIN))
            return
        }

        val response = forward(udp.payload)
            ?: Dns.buildErrorResponse(udp.payload, query.questionEnd, RCODE_SERVFAIL)
        send(parsed, udp.srcPort, response)
    }

    private fun forward(query: ByteArray): ByteArray? {
        for (upstream in UPSTREAMS) {
            var socket: DatagramSocket? = null
            try {
                socket = DatagramSocket()
                if (!protect(socket)) continue
                socket.soTimeout = 3000
                socket.send(DatagramPacket(query, query.size, InetAddress.getByName(upstream), 53))

                val buffer = ByteArray(4096)
                val response = DatagramPacket(buffer, buffer.size)
                socket.receive(response)
                if (response.length > 0) return buffer.copyOf(response.length)
            } catch (_: Throwable) {
                // Fall through to the next upstream.
            } finally {
                socket?.close()
            }
        }
        return null
    }

    private fun send(parsed: Ipv4.Packet, clientPort: Int, dnsPayload: ByteArray) {
        val stream = output ?: return
        val reply = Ipv4.buildUdp(
            srcAddress = parsed.dstAddress,
            dstAddress = parsed.srcAddress,
            srcPort = 53,
            dstPort = clientPort,
            payload = dnsPayload
        )
        synchronized(writeLock) {
            try {
                stream.write(reply)
            } catch (_: Exception) {
                // The tunnel is closing.
            }
        }
    }

    private fun startForegroundCompat() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val manager = getSystemService(NotificationManager::class.java)
            val channel = NotificationChannel(
                CHANNEL_ID,
                "Ad blocking status",
                NotificationManager.IMPORTANCE_LOW
            ).apply { setShowBadge(false) }
            manager.createNotificationChannel(channel)
        }
        startForeground(NOTIFICATION_ID, buildNotification())
    }

    private fun buildNotification(): Notification {
        val openApp = PendingIntent.getActivity(
            this,
            0,
            Intent(this, MainActivity::class.java),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, CHANNEL_ID)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this)
        }
        return builder
            .setContentTitle("TV AdBlock is on")
            .setContentText("${Stats.blocked.get()} blocked of ${Stats.queries.get()} queries")
            .setSmallIcon(android.R.drawable.ic_lock_lock)
            .setContentIntent(openApp)
            .setOngoing(true)
            .build()
    }

    private fun cleanup() {
        if (cleanedUp) return
        cleanedUp = true
        running = false
        Stats.running = false

        try { input?.close() } catch (_: Exception) {}
        try { output?.close() } catch (_: Exception) {}
        try { tunnel?.close() } catch (_: Exception) {}
        input = null
        output = null
        tunnel = null
        worker = null

        pool?.shutdownNow()
        pool = null

        try { stopForeground(true) } catch (_: Exception) {}
    }

    override fun onRevoke() {
        cleanup()
        stopSelf()
        super.onRevoke()
    }

    override fun onDestroy() {
        cleanup()
        super.onDestroy()
    }
}
