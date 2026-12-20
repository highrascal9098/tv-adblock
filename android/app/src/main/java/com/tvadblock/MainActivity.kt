package com.tvadblock

import android.Manifest
import android.app.Activity
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Color
import android.graphics.Typeface
import android.net.VpnService
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.view.Gravity
import android.view.View
import android.widget.Button
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView
import android.widget.Toast

class MainActivity : Activity() {

    private lateinit var statusView: TextView
    private lateinit var statsView: TextView
    private lateinit var detailView: TextView
    private lateinit var startButton: Button
    private lateinit var stopButton: Button
    private lateinit var updateButton: Button

    private val handler = Handler(Looper.getMainLooper())
    private val ticker = object : Runnable {
        override fun run() {
            render()
            handler.postDelayed(this, 1000)
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        setContentView(buildUi())
        requestNotificationPermissionIfNeeded()
        refreshBlocklistAsync()
    }

    override fun onStart() {
        super.onStart()
        handler.post(ticker)
        startButton.post { startButton.requestFocus() }
    }

    override fun onStop() {
        handler.removeCallbacks(ticker)
        super.onStop()
    }

    private fun buildUi(): View {
        val root = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(dp(48), dp(32), dp(48), dp(32))
            setBackgroundColor(BACKGROUND)
            gravity = Gravity.START
        }

        root.addView(TextView(this).apply {
            text = "TV AdBlock"
            textSize = 34f
            setTextColor(TEXT)
            typeface = Typeface.DEFAULT_BOLD
        })
        root.addView(TextView(this).apply {
            text = "System-wide DNS ad blocking for Android TV"
            textSize = 15f
            setTextColor(MUTED)
            setPadding(0, dp(4), 0, dp(24))
        })

        statusView = TextView(this).apply {
            textSize = 26f
            typeface = Typeface.DEFAULT_BOLD
        }
        root.addView(statusView)

        statsView = TextView(this).apply {
            textSize = 17f
            setTextColor(TEXT)
            setPadding(0, dp(8), 0, 0)
        }
        root.addView(statsView)

        detailView = TextView(this).apply {
            textSize = 14f
            setTextColor(MUTED)
            setPadding(0, dp(6), 0, dp(24))
        }
        root.addView(detailView)

        val buttons = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.START
        }
        startButton = button("Start protection") { startProtection() }
        stopButton = button("Stop") { stopProtection() }
        updateButton = button("Update blocklist") { updateBlocklist() }
        val smartTubeButton = button("Open SmartTube") { openSmartTube() }
        buttons.addView(startButton)
        buttons.addView(stopButton)
        buttons.addView(updateButton)
        buttons.addView(smartTubeButton)
        root.addView(buttons)

        root.addView(TextView(this).apply {
            text = "Blocks ads served from their own domains in every app. " +
                "YouTube ads need SmartTube. Ads stitched into a video stream " +
                "(Hotstar, Prime Video, live sports) cannot be blocked by DNS."
            textSize = 13f
            setTextColor(MUTED)
            setPadding(0, dp(28), 0, 0)
        })

        return ScrollView(this).apply {
            setBackgroundColor(BACKGROUND)
            addView(root)
        }
    }

    private fun button(label: String, onClick: () -> Unit): Button =
        Button(this).apply {
            text = label
            setAllCaps(false)
            textSize = 16f
            setPadding(dp(20), dp(10), dp(20), dp(10))
            setOnClickListener { onClick() }
            layoutParams = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.WRAP_CONTENT,
                LinearLayout.LayoutParams.WRAP_CONTENT
            ).apply { marginEnd = dp(12) }
        }

    private fun render() {
        val running = Stats.running
        statusView.text = if (running) "Protection: ON" else "Protection: OFF"
        statusView.setTextColor(if (running) GREEN else RED)
        statsView.text =
            "Blocked ${Stats.blocked.get()} of ${Stats.queries.get()} queries  ·  ${Stats.blocklistSize} domains loaded"

        val details = StringBuilder()
        details.append("Last blocked: ").append(Stats.lastBlocked ?: "—")
        if (Stats.lastUpdate > 0) {
            details.append("   ·   list updated ").append(relativeTime(Stats.lastUpdate))
        }
        Stats.lastError?.let { details.append("\nError: ").append(it) }
        detailView.text = details.toString()

        startButton.isEnabled = !running
        stopButton.isEnabled = running
        updateButton.isEnabled = !BlocklistUpdater.updating
    }

    private fun startProtection() {
        val consent = VpnService.prepare(this)
        if (consent != null) {
            startActivityForResult(consent, REQUEST_VPN)
        } else {
            launchVpnService()
        }
    }

    private fun launchVpnService() {
        val intent = Intent(this, AdBlockVpnService::class.java)
            .setAction(AdBlockVpnService.ACTION_START)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            startForegroundService(intent)
        } else {
            startService(intent)
        }
    }

    private fun stopProtection() {
        stopService(Intent(this, AdBlockVpnService::class.java))
        Stats.running = false
        render()
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == REQUEST_VPN) {
            if (resultCode == RESULT_OK) {
                launchVpnService()
            } else {
                Toast.makeText(this, "VPN permission was not granted", Toast.LENGTH_LONG).show()
            }
        }
    }

    private fun updateBlocklist() {
        if (BlocklistUpdater.updating) return
        updateButton.isEnabled = false
        updateButton.text = "Updating…"
        BlocklistUpdater.update(this) { ok, message ->
            runOnUiThread {
                updateButton.text = "Update blocklist"
                updateButton.isEnabled = true
                val text = if (ok) message else "Update failed: $message"
                Toast.makeText(this, text, Toast.LENGTH_LONG).show()
                render()
            }
        }
    }

    private fun openSmartTube() {
        for (pkg in SMARTTUBE_PACKAGES) {
            val intent = packageManager.getLaunchIntentForPackage(pkg)
            if (intent != null) {
                startActivity(intent)
                return
            }
        }
        Toast.makeText(this, "SmartTube is not installed. See kit/README.md.", Toast.LENGTH_LONG).show()
    }

    private fun refreshBlocklistAsync() {
        Thread {
            Blocklist.load(this)
            runOnUiThread { render() }
        }.start()
    }

    private fun requestNotificationPermissionIfNeeded() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
            checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
        ) {
            requestPermissions(
                arrayOf(Manifest.permission.POST_NOTIFICATIONS),
                REQUEST_NOTIFICATIONS
            )
        }
    }

    private fun relativeTime(timestamp: Long): String {
        val delta = System.currentTimeMillis() - timestamp
        return when {
            delta < 60_000 -> "just now"
            delta < 3_600_000 -> "${delta / 60_000} min ago"
            delta < 86_400_000 -> "${delta / 3_600_000} h ago"
            else -> "${delta / 86_400_000} d ago"
        }
    }

    private fun dp(value: Int): Int = (value * resources.displayMetrics.density).toInt()

    companion object {
        private const val REQUEST_VPN = 42
        private const val REQUEST_NOTIFICATIONS = 43
        private val SMARTTUBE_PACKAGES = listOf("org.smarttube.stable", "com.teamsmart.videomanager.tv")

        private val BACKGROUND = Color.parseColor("#0B0F14")
        private val TEXT = Color.parseColor("#E6EDF3")
        private val MUTED = Color.parseColor("#8B98A5")
        private val GREEN = Color.parseColor("#3FB950")
        private val RED = Color.parseColor("#F85149")
    }
}
