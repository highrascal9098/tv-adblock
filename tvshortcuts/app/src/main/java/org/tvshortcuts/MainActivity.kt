package org.tvshortcuts

import android.app.Activity
import android.content.Intent
import android.graphics.Color
import android.os.Bundle
import android.provider.Settings
import android.view.Gravity
import android.view.ViewGroup
import android.widget.*

class MainActivity : Activity() {
    override fun onCreate(b: Bundle?) {
        super.onCreate(b)

        val ed = EditText(this).apply {
            setText(Shortcuts.raw(this@MainActivity))
            textSize = 18f
            gravity = Gravity.TOP
            setTextColor(Color.WHITE)
            setHintTextColor(Color.GRAY)
            minLines = 6
        }
        val save = Button(this).apply {
            text = "Save shortcuts"
            setOnClickListener {
                Shortcuts.save(this@MainActivity, ed.text.toString())
                Toast.makeText(this@MainActivity, "Saved", Toast.LENGTH_SHORT).show()
            }
        }
        val acc = Button(this).apply {
            text = "1) Enable 'TV Shortcuts' in Accessibility settings"
            setOnClickListener { startActivity(Intent(Settings.ACTION_ACCESSIBILITY_SETTINGS)) }
        }
        val help = TextView(this).apply {
            text = "Type 200 = JioHotstar  ·  201 = ETV Win\n999 record a shortcut  ·  Info / # / 998 shortcut list"
            textSize = 15f
            setTextColor(Color.LTGRAY)
            setPadding(0, 12, 0, 12)
        }
        val scroll = ScrollView(this).apply {
            addView(ed, ViewGroup.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT))
        }
        setContentView(LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(60, 40, 60, 40)
            addView(TextView(this@MainActivity).apply {
                text = "TV Shortcuts: type a number on the remote to launch an app or serial"
                textSize = 20f
                setTextColor(Color.WHITE)
            })
            addView(help)
            addView(acc)
            addView(scroll, LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, 0, 1f))
            addView(save)
        })
    }
}
