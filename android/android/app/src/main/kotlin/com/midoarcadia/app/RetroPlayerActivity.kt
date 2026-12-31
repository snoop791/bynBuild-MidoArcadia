package com.midoarcadia.app

import android.app.Activity
import android.media.AudioAttributes
import android.media.AudioFormat
import android.media.AudioManager
import android.media.AudioTrack
import android.os.Bundle
import android.view.Gravity
import android.view.KeyEvent
import android.view.MotionEvent
import android.view.SurfaceHolder
import android.view.SurfaceView
import android.view.View
import android.view.WindowManager
import android.widget.Button
import android.widget.FrameLayout
import android.widget.Toast
import java.io.File
import kotlin.math.abs

/**
 * Nativer Libretro-Player (läuft in eigenem Prozess `:retro` — ein Core-Absturz
 * beendet nicht die Flutter-App). Video: ANativeWindow (Software-Blit im Frontend).
 * Audio: AudioTrack-Pump aus dem Frontend-Ringpuffer. Eingabe: Touch-Overlay + Gamepad.
 */
class RetroPlayerActivity : Activity(), SurfaceHolder.Callback {

    companion object {
        init {
            System.loadLibrary("mgvretro")
        }
        // Libretro-Buttons (IDs wie im Frontend)
        const val BTN_B = 0
        const val BTN_Y = 1
        const val BTN_SELECT = 2
        const val BTN_START = 3
        const val BTN_UP = 4
        const val BTN_DOWN = 5
        const val BTN_LEFT = 6
        const val BTN_RIGHT = 7
        const val BTN_A = 8
        const val BTN_X = 9
        const val BTN_L = 10
        const val BTN_R = 11
    }

    @External fun nativeLoadCore(path: String): String
    @External fun nativeLoadGame(path: String): String
    @External fun nativeAttachSurface(surface: android.view.Surface)
    @External fun nativeDetachSurface()
    @External fun nativeRunFrame()
    @External fun nativeSetButtons(mask: Int)
    @External fun nativeSetAnalog(index: Int, value: Int)
    @External fun nativePumpAudio(out: ShortArray, maxFrames: Int): Int
    @External fun nativeSaveState(path: String): Boolean
    @External fun nativeLoadState(path: String): Boolean
    @External fun nativeSaveSram(path: String): Boolean
    @External fun nativeLoadSram(path: String): Boolean
    @External fun nativeSampleRate(): Double
    @External fun nativeFps(): Double
    @External fun nativeUnload()

    private var surfaceView: SurfaceView? = null
    private var running = false
    private var paused = false
    private var frameThread: Thread? = null
    private var audioThread: Thread? = null
    private var audioTrack: AudioTrack? = null
    private var buttonsMask = 0
    private var romPath: String = ""
    private var sramPath: String = ""

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        romPath = intent.getStringExtra("romPath") ?: ""
        val corePath = intent.getStringExtra("corePath") ?: ""
        val gameId = intent.getStringExtra("gameId") ?: File(romPath).nameWithoutExtension
        val safeId = gameId.replace(Regex("[^A-Za-z0-9._-]"), "_")
        val baseDir = File(filesDir, "mgv/savestates/native/$safeId")
        if (!baseDir.exists()) baseDir.mkdirs()
        sramPath = File(baseDir, "save.sram").absolutePath

        if (romPath.isEmpty() || corePath.isEmpty()) {
            finishWithError("ROM/Core-Pfad fehlt")
            return
        }

        val root = FrameLayout(this)
        val sv = SurfaceView(this)
        sv.holder.addCallback(this)
        root.addView(sv, FrameLayout.LayoutParams(FrameLayout.LayoutParams.MATCH_PARENT, FrameLayout.LayoutParams.MATCH_PARENT))
        surfaceView = sv
        buildTouchControls(root)
        setContentView(root)

        Thread {
            val coreErr = nativeLoadCore(corePath)
            if (coreErr.isNotEmpty()) {
                runOnUiThread { finishWithError("Core konnte nicht geladen werden: $coreErr") }
                return@Thread
            }
            val gameErr = nativeLoadGame(romPath)
            if (gameErr.isNotEmpty()) {
                runOnUiThread { finishWithError("Spiel konnte nicht geladen werden: $gameErr (Datei/Core/BIOS prüfen)") }
                return@Thread
            }
            if (File(sramPath).exists()) {
                nativeLoadSram(sramPath)
            }
            startAudio()
            running = true
            frameThread = Thread({
                val fps = nativeFps().let { if (it in 1.0..240.0) it else 60.0 }
                val frameNs = (1_000_000_000.0 / fps).toLong()
                var next = System.nanoTime()
                while (running) {
                    if (!paused) {
                        try { nativeRunFrame() } catch (t: Throwable) {
                            running = false
                            runOnUiThread { finishWithError("Emulator-Fehler: ${t.message}") }
                            break
                        }
                    }
                    next += frameNs
                    val sleepMs = (next - System.nanoTime()) / 1_000_000
                    if (sleepMs > 0) {
                        try { Thread.sleep(sleepMs) } catch (_: InterruptedException) { break }
                    } else if (sleepMs < -50) {
                        next = System.nanoTime()
                    }
                }
            }, "mgvretro-frames")
            frameThread?.start()
        }.start()
    }

    private fun finishWithError(message: String) {
        Toast.makeText(this, message, Toast.LENGTH_LONG).show()
        setResult(Activity.RESULT_CANCELED, android.content.Intent().putExtra("error", message))
        finish()
    }

    private fun startAudio() {
        val rate = nativeSampleRate().toInt().let { if (it in 8000..192000) it else 44100 }
        val minBuf = AudioTrack.getMinBufferSize(rate, AudioFormat.CHANNEL_OUT_MONO, AudioFormat.ENCODING_PCM_16BIT)
        val track = AudioTrack(
            AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_GAME).setContentType(AudioAttributes.CONTENT_TYPE_MUSIC).build(),
            AudioFormat.Builder().setEncoding(AudioFormat.ENCODING_PCM_16BIT).setSampleRate(rate).setChannelMask(AudioFormat.CHANNEL_OUT_MONO).build(),
            maxOf(minBuf, rate / 4),
            AudioTrack.MODE_STREAM,
            AudioManager.AUDIO_SESSION_ID_GENERATE
        )
        audioTrack = track
        track.play()
        audioThread = Thread({
            val buf = ShortArray(1024)
            while (running) {
                val frames = try { nativePumpAudio(buf, buf.size) } catch (_: Throwable) { 0 }
                if (frames > 0) {
                    track.write(buf, 0, frames)
                } else {
                    try { Thread.sleep(5) } catch (_: InterruptedException) { break }
                }
            }
        }, "mgvretro-audio")
        audioThread?.start()
    }

    private fun updateButtons() {
        try { nativeSetButtons(buttonsMask) } catch (_: Throwable) { /* Frontend noch nicht bereit */ }
    }

    private fun padButton(label: String, bit: Int, gravity: Int, marginStart: Int = 0, marginTop: Int = 0, marginEnd: Int = 0, marginBottom: Int = 0): Button {
        val b = Button(this)
        b.text = label
        b.alpha = 0.55f
        val lp = FrameLayout.LayoutParams(64.dp, 64.dp, gravity)
        lp.setMargins(marginStart.dp, marginTop.dp, marginEnd.dp, marginBottom.dp)
        b.layoutParams = lp
        b.setOnTouchListener { _, ev ->
            when (ev.action) {
                MotionEvent.ACTION_DOWN -> { buttonsMask = buttonsMask or (1 shl bit); updateButtons(); b.alpha = 1f }
                MotionEvent.ACTION_UP, MotionEvent.ACTION_CANCEL -> { buttonsMask = buttonsMask and (1 shl bit).inv(); updateButtons(); b.alpha = 0.55f }
            }
            true
        }
        return b
    }

    private fun buildTouchControls(root: FrameLayout) {
        // D-Pad links
        root.addView(padButton("▲", BTN_UP, Gravity.BOTTOM or Gravity.START, marginStart = 76, marginBottom = 140))
        root.addView(padButton("▼", BTN_DOWN, Gravity.BOTTOM or Gravity.START, marginStart = 76, marginBottom = 12))
        root.addView(padButton("◀", BTN_LEFT, Gravity.BOTTOM or Gravity.START, marginStart = 12, marginBottom = 76))
        root.addView(padButton("▶", BTN_RIGHT, Gravity.BOTTOM or Gravity.START, marginStart = 140, marginBottom = 76))
        // Aktionsbuttons rechts
        root.addView(padButton("A", BTN_A, Gravity.BOTTOM or Gravity.END, marginEnd = 24, marginBottom = 96))
        root.addView(padButton("B", BTN_B, Gravity.BOTTOM or Gravity.END, marginEnd = 100, marginBottom = 52))
        root.addView(padButton("X", BTN_X, Gravity.BOTTOM or Gravity.END, marginEnd = 62, marginBottom = 140))
        root.addView(padButton("Y", BTN_Y, Gravity.BOTTOM or Gravity.END, marginEnd = 140, marginBottom = 96))
        root.addView(padButton("L", BTN_L, Gravity.TOP or Gravity.END, marginEnd = 150, marginTop = 52))
        root.addView(padButton("R", BTN_R, Gravity.TOP or Gravity.END, marginEnd = 76, marginTop = 52))
        root.addView(padButton("SEL", BTN_SELECT, Gravity.TOP or Gravity.START, marginStart = 12, marginTop = 12))
        val startBtn = padButton("▶❚❚", BTN_START, Gravity.TOP or Gravity.CENTER_HORIZONTAL, marginTop = 12)
        // Start-Button des Systems startet zugleich Pause per langem Druck — hier: normal = START, Pause über separaten Knopf unten
        root.addView(startBtn)
        val pauseBtn = Button(this)
        pauseBtn.text = "⏸"
        pauseBtn.alpha = 0.7f
        val plp = FrameLayout.LayoutParams(56.dp, 56.dp, Gravity.TOP or Gravity.END)
        plp.setMargins(0, 12.dp, 12.dp, 0)
        pauseBtn.layoutParams = plp
        pauseBtn.setOnClickListener { togglePause() }
        root.addView(pauseBtn)
    }

    private val Int.dp: Int get() = (this * resources.displayMetrics.density).toInt()

    private fun togglePause() {
        paused = !paused
        if (paused) {
            try { nativeSaveSram(sramPath) } catch (_: Throwable) { }
        }
        Toast.makeText(this, if (paused) "Pause" else "Weiter", Toast.LENGTH_SHORT).show()
    }

    override fun surfaceCreated(holder: SurfaceHolder) {
        try { nativeAttachSurface(holder.surface) } catch (_: Throwable) { }
    }

    override fun surfaceChanged(holder: SurfaceHolder, format: Int, width: Int, height: Int) {
        try { nativeAttachSurface(holder.surface) } catch (_: Throwable) { }
    }

    override fun surfaceDestroyed(holder: SurfaceHolder) {
        try { nativeDetachSurface() } catch (_: Throwable) { }
    }

    // --- Gamepad / Tastatur ---
    private fun setBit(bit: Int, down: Boolean) {
        buttonsMask = if (down) buttonsMask or (1 shl bit) else buttonsMask and (1 shl bit).inv()
        updateButtons()
    }

    override fun onKeyDown(keyCode: Int, event: KeyEvent?): Boolean {
        val bit = mapOf(
            KeyEvent.KEYCODE_DPAD_UP to BTN_UP,
            KeyEvent.KEYCODE_DPAD_DOWN to BTN_DOWN,
            KeyEvent.KEYCODE_DPAD_LEFT to BTN_LEFT,
            KeyEvent.KEYCODE_DPAD_RIGHT to BTN_RIGHT,
            KeyEvent.KEYCODE_BUTTON_A to BTN_A,
            KeyEvent.KEYCODE_BUTTON_B to BTN_B,
            KeyEvent.KEYCODE_BUTTON_X to BTN_X,
            KeyEvent.KEYCODE_BUTTON_Y to BTN_Y,
            KeyEvent.KEYCODE_BUTTON_L1 to BTN_L,
            KeyEvent.KEYCODE_BUTTON_R1 to BTN_R,
            KeyEvent.KEYCODE_BUTTON_L2 to BTN_L2(),
            KeyEvent.KEYCODE_BUTTON_R2 to BTN_R2(),
            KeyEvent.KEYCODE_BUTTON_SELECT to BTN_SELECT,
            KeyEvent.KEYCODE_BUTTON_START to BTN_START,
            KeyEvent.KEYCODE_ENTER to BTN_START,
            KeyEvent.KEYCODE_SPACE to BTN_A,
            KeyEvent.KEYCODE_Z to BTN_B,
            KeyEvent.KEYCODE_W to BTN_UP,
            KeyEvent.KEYCODE_S to BTN_DOWN,
            KeyEvent.KEYCODE_A to BTN_LEFT,
            KeyEvent.KEYCODE_D to BTN_RIGHT
        )[keyCode]
        if (bit != null) { setBit(bit, true); return true }
        if (keyCode == KeyEvent.KEYCODE_ESCAPE) { togglePause(); return true }
        return if (event != null) super.onKeyDown(keyCode, event) else false
    }

    private fun BTN_L2(): Int = 12
    private fun BTN_R2(): Int = 13

    override fun onKeyUp(keyCode: Int, event: KeyEvent?): Boolean {
        val bit = mapOf(
            KeyEvent.KEYCODE_DPAD_UP to BTN_UP,
            KeyEvent.KEYCODE_DPAD_DOWN to BTN_DOWN,
            KeyEvent.KEYCODE_DPAD_LEFT to BTN_LEFT,
            KeyEvent.KEYCODE_DPAD_RIGHT to BTN_RIGHT,
            KeyEvent.KEYCODE_BUTTON_A to BTN_A,
            KeyEvent.KEYCODE_BUTTON_B to BTN_B,
            KeyEvent.KEYCODE_BUTTON_X to BTN_X,
            KeyEvent.KEYCODE_BUTTON_Y to BTN_Y,
            KeyEvent.KEYCODE_BUTTON_L1 to BTN_L,
            KeyEvent.KEYCODE_BUTTON_R1 to BTN_R,
            KeyEvent.KEYCODE_BUTTON_L2 to BTN_L2(),
            KeyEvent.KEYCODE_BUTTON_R2 to BTN_R2(),
            KeyEvent.KEYCODE_BUTTON_SELECT to BTN_SELECT,
            KeyEvent.KEYCODE_BUTTON_START to BTN_START,
            KeyEvent.KEYCODE_ENTER to BTN_START,
            KeyEvent.KEYCODE_SPACE to BTN_A,
            KeyEvent.KEYCODE_Z to BTN_B,
            KeyEvent.KEYCODE_W to BTN_UP,
            KeyEvent.KEYCODE_S to BTN_DOWN,
            KeyEvent.KEYCODE_A to BTN_LEFT,
            KeyEvent.KEYCODE_D to BTN_RIGHT
        )[keyCode]
        if (bit != null) { setBit(bit, false); return true }
        return if (event != null) super.onKeyUp(keyCode, event) else false
    }

    override fun onGenericMotionEvent(event: MotionEvent?): Boolean {
        if (event != null && event.action == MotionEvent.ACTION_MOVE) {
            val lx = event.getAxisValue(MotionEvent.AXIS_X)
            val ly = event.getAxisValue(MotionEvent.AXIS_Y)
            val rx = event.getAxisValue(MotionEvent.AXIS_RX)
            val ry = event.getAxisValue(MotionEvent.AXIS_RY)
            fun scale(v: Float): Int = (v.coerceIn(-1f, 1f) * 32767).toInt()
            try {
                if (abs(lx) > 0.01f || abs(ly) > 0.01f) { nativeSetAnalog(0, scale(lx)); nativeSetAnalog(1, scale(ly)) }
                if (abs(rx) > 0.01f || abs(ry) > 0.01f) { nativeSetAnalog(2, scale(rx)); nativeSetAnalog(3, scale(ry)) }
            } catch (_: Throwable) { }
        }
        return if (event != null) super.onGenericMotionEvent(event) else false
    }

    override fun onDestroy() {
        running = false
        try { nativeSaveSram(sramPath) } catch (_: Throwable) { }
        try { audioTrack?.stop(); audioTrack?.release() } catch (_: Throwable) { }
        audioTrack = null
        frameThread?.interrupt()
        audioThread?.interrupt()
        try { nativeUnload() } catch (_: Throwable) { }
        super.onDestroy()
    }
}
