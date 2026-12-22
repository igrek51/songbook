package dev.igrek.songbook

import android.Manifest
import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Intent
import android.content.pm.PackageManager
import android.media.AudioAttributes
import android.media.AudioFormat
import android.media.AudioRecord
import android.media.AudioTrack
import android.media.MediaRecorder
import android.media.audiofx.AutomaticGainControl
import android.media.audiofx.NoiseSuppressor
import android.media.session.MediaSession
import android.media.session.PlaybackState
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Process
import android.provider.DocumentsContract
import android.provider.OpenableColumns
import android.util.Log
import android.view.KeyEvent
import android.view.View
import android.view.WindowInsets
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.BasicMessageChannel
import io.flutter.plugin.common.BinaryCodec
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.BufferedReader
import java.io.ByteArrayOutputStream
import java.io.InputStreamReader
import java.io.OutputStreamWriter
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicBoolean
import kotlin.math.PI
import kotlin.math.exp
import kotlin.math.sin

class MainActivity : FlutterActivity() {
    companion object {
        private const val METHOD_CHANNEL = "dev.igrek.songbook/platform"
        private const val EVENT_CHANNEL = "dev.igrek.songbook/platform_events"
        private const val MIC_PCM_CHANNEL = "dev.igrek.songbook/mic_pcm"
        private const val TUNER_LOG_TAG = "SongbookTuner"

        private const val REQ_PICK_SAF_FOLDER = 9101
        private const val REQ_OPEN_TEXT_FILE = 9102
        private const val REQ_SAVE_TEXT_FILE = 9103
        private const val REQ_OPEN_BINARY_FILE = 9104
        private const val REQ_SAVE_BINARY_FILE = 9105
        private const val REQ_RECORD_AUDIO = 9106
    }

    private var eventSink: EventChannel.EventSink? = null
    @Volatile
    private var micPcmChannel: BasicMessageChannel<ByteBuffer>? = null
    private var micSessionRunning: AtomicBoolean? = null
    private var micRecord: AudioRecord? = null
    private var micThread: Thread? = null
    private var micNoiseSuppressor: NoiseSuppressor? = null
    private var micAgc: AutomaticGainControl? = null
    private var pendingMicResult: MethodChannel.Result? = null
    private var pendingMicSampleRate: Int = 44100
    private var pendingMicHopSize: Int = 1024
    private var interceptVolumeKeys: Boolean = false
    private var interceptMediaButtons: Boolean = false
    private var initialDeepLink: String? = null
    private var mediaSession: MediaSession? = null

    private var pendingResult: MethodChannel.Result? = null
    private var pendingSaveContent: String? = null
    private var pendingSaveBytes: ByteArray? = null
    private val ioExecutor = Executors.newSingleThreadExecutor()
    private val audioExecutor = Executors.newSingleThreadExecutor()
    private val insetsSyncRunnable = Runnable { applyFreshWindowInsets() }

    private fun applyFreshWindowInsets() {
        val decor = window?.decorView ?: return
        decor.requestApplyInsets()
        findViewById<View>(android.R.id.content)?.requestApplyInsets()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            val rootInsets = decor.rootWindowInsets
            if (rootInsets != null && !rootInsets.isVisible(WindowInsets.Type.ime())) {
                decor.dispatchApplyWindowInsets(rootInsets)
            }
        }
    }

    private fun scheduleWindowInsetsSync() {
        val decor = window?.decorView ?: return
        decor.removeCallbacks(insetsSyncRunnable)
        applyFreshWindowInsets()
        decor.postDelayed(insetsSyncRunnable, 150L)
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        initialDeepLink = extractDeepLink(intent)
    }

    override fun onResume() {
        super.onResume()
        scheduleWindowInsetsSync()
    }

    override fun onPause() {
        window?.decorView?.removeCallbacks(insetsSyncRunnable)
        super.onPause()
    }

    override fun onWindowFocusChanged(hasFocus: Boolean) {
        super.onWindowFocusChanged(hasFocus)
        if (hasFocus) {
            scheduleWindowInsetsSync()
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        EventChannel(flutterEngine.dartExecutor.binaryMessenger, EVENT_CHANNEL)
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    eventSink = events
                    val buffered = initialDeepLink
                    if (buffered != null && events != null) {
                        initialDeepLink = null
                        events.success(mapOf("type" to "deep_link", "url" to buffered))
                    }
                }

                override fun onCancel(arguments: Any?) {
                    eventSink = null
                }
            })

        // Use a persistent BinaryCodec BasicMessageChannel for raw PCM hops
        // instead of EventChannel so there is zero listen/cancel activeSink
        // race and zero StandardMethodCodec envelope overhead.
        micPcmChannel = BasicMessageChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            MIC_PCM_CHANNEL,
            BinaryCodec.INSTANCE
        )

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, METHOD_CHANNEL)
            .setMethodCallHandler { call, result ->
                handleMethodCall(call, result)
            }
    }

    private fun handleMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "setWakeLock" -> {
                val enabled = call.argument<Boolean>("enabled") ?: false
                runOnUiThread {
                    if (enabled) {
                        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                    } else {
                        window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                    }
                    result.success(true)
                }
            }

            "setVolumeKeyIntercept" -> {
                interceptVolumeKeys = call.argument<Boolean>("enabled") ?: false
                result.success(true)
            }

            "setMediaButtonIntercept" -> {
                val enabled = call.argument<Boolean>("enabled") ?: false
                interceptMediaButtons = enabled
                updateMediaSession(enabled)
                result.success(true)
            }

            "getInitialDeepLink" -> {
                val link = initialDeepLink
                initialDeepLink = null
                result.success(link)
            }

            "pickSafFolder" -> {
                if (pendingResult != null) {
                    result.error("BUSY", "Another file picker is already open", null)
                    return
                }
                val picker = Intent(Intent.ACTION_OPEN_DOCUMENT_TREE).apply {
                    addFlags(
                        Intent.FLAG_GRANT_READ_URI_PERMISSION or
                            Intent.FLAG_GRANT_WRITE_URI_PERMISSION or
                            Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION or
                            Intent.FLAG_GRANT_PREFIX_URI_PERMISSION
                    )
                }
                launchPickerForResult(picker, REQ_PICK_SAF_FOLDER, result)
            }

            "writeSafFile" -> {
                val treeUriStr = call.argument<String>("treeUri")
                val filename = call.argument<String>("filename")
                val content = call.argument<String>("content") ?: ""
                val mimeType = call.argument<String>("mimeType") ?: "application/json"
                if (treeUriStr.isNullOrBlank() || filename.isNullOrBlank()) {
                    result.error("INVALID_ARGS", "treeUri and filename are required", null)
                    return
                }
                ioExecutor.execute {
                    try {
                        writeSafDocument(Uri.parse(treeUriStr), filename, content, mimeType)
                        runOnUiThread { result.success(true) }
                    } catch (e: Exception) {
                        runOnUiThread { result.error("SAF_WRITE_ERROR", e.message, null) }
                    }
                }
            }

            "readSafFile" -> {
                val treeUriStr = call.argument<String>("treeUri")
                val filename = call.argument<String>("filename")
                if (treeUriStr.isNullOrBlank() || filename.isNullOrBlank()) {
                    result.error("INVALID_ARGS", "treeUri and filename are required", null)
                    return
                }
                ioExecutor.execute {
                    try {
                        val text = readSafDocument(Uri.parse(treeUriStr), filename)
                        runOnUiThread { result.success(text) }
                    } catch (e: Exception) {
                        runOnUiThread { result.error("SAF_READ_ERROR", e.message, null) }
                    }
                }
            }

            "pickOpenTextFile" -> {
                if (pendingResult != null) {
                    result.error("BUSY", "Another file picker is already open", null)
                    return
                }
                val picker = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                    addCategory(Intent.CATEGORY_OPENABLE)
                    type = "*/*"
                    putExtra(
                        Intent.EXTRA_MIME_TYPES,
                        arrayOf(
                            "text/plain",
                            "application/json",
                            "application/pdf",
                            "application/octet-stream",
                            "*/*"
                        )
                    )
                }
                launchPickerForResult(picker, REQ_OPEN_TEXT_FILE, result)
            }

            "saveTextFile" -> {
                if (pendingResult != null) {
                    result.error("BUSY", "Another file picker is already open", null)
                    return
                }
                val suggestedName = call.argument<String>("suggestedName") ?: "songbook-backup.json"
                val content = call.argument<String>("content") ?: ""
                val mimeType = call.argument<String>("mimeType") ?: "application/json"
                pendingSaveContent = content
                val saver = Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
                    addCategory(Intent.CATEGORY_OPENABLE)
                    type = mimeType
                    putExtra(Intent.EXTRA_TITLE, suggestedName)
                }
                launchPickerForResult(saver, REQ_SAVE_TEXT_FILE, result)
            }

            "pickOpenBinaryFile" -> {
                if (pendingResult != null) {
                    result.error("BUSY", "Another file picker is already open", null)
                    return
                }
                val picker = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                    addCategory(Intent.CATEGORY_OPENABLE)
                    type = "*/*"
                    putExtra(
                        Intent.EXTRA_MIME_TYPES,
                        arrayOf(
                            "application/zip",
                            "application/x-zip-compressed",
                            "application/octet-stream",
                            "*/*"
                        )
                    )
                }
                launchPickerForResult(picker, REQ_OPEN_BINARY_FILE, result)
            }

            "saveBinaryFile" -> {
                if (pendingResult != null) {
                    result.error("BUSY", "Another file picker is already open", null)
                    return
                }
                val suggestedName = call.argument<String>("suggestedName") ?: "songbook-songs.zip"
                val bytes = call.argument<ByteArray>("bytes") ?: ByteArray(0)
                val mimeType = call.argument<String>("mimeType") ?: "application/zip"
                pendingSaveBytes = bytes
                val saver = Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
                    addCategory(Intent.CATEGORY_OPENABLE)
                    type = mimeType
                    putExtra(Intent.EXTRA_TITLE, suggestedName)
                }
                launchPickerForResult(saver, REQ_SAVE_BINARY_FILE, result)
            }

            "shareText" -> {
                val text = call.argument<String>("text") ?: ""
                val subject = call.argument<String>("subject")
                if (text.isEmpty()) {
                    result.success(false)
                    return
                }
                val shareIntent = Intent(Intent.ACTION_SEND).apply {
                    type = "text/plain"
                    putExtra(Intent.EXTRA_TEXT, text)
                    if (!subject.isNullOrBlank()) {
                        putExtra(Intent.EXTRA_SUBJECT, subject)
                    }
                }
                startActivity(Intent.createChooser(shareIntent, subject ?: "Share"))
                result.success(true)
            }

            "openExternalUrl" -> {
                val url = call.argument<String>("url")
                if (url.isNullOrBlank()) {
                    result.success(false)
                    return
                }
                try {
                    val viewIntent = Intent(Intent.ACTION_VIEW, Uri.parse(url))
                    startActivity(viewIntent)
                    result.success(true)
                } catch (_: Exception) {
                    result.success(false)
                }
            }

            "playStrumTone" -> {
                val strokeType = call.argument<String>("strokeType") ?: "down"
                playSynthesizedStrumTone(strokeType)
                result.success(true)
            }

            "playPcmAudio" -> {
                val pcm16 = call.argument<ByteArray>("pcm16")
                val sampleRate = call.argument<Int>("sampleRate") ?: 44100
                if (pcm16 == null || pcm16.isEmpty()) {
                    result.success(false)
                } else {
                    playPcm16Audio(pcm16, sampleRate)
                    result.success(true)
                }
            }

            "startMicCapture" -> {
                val sampleRate = call.argument<Int>("sampleRate") ?: 44100
                val hopSize = call.argument<Int>("hopSize") ?: 1024
                requestAndStartMicCapture(sampleRate, hopSize, result)
            }

            "stopMicCapture" -> {
                stopMicCapture()
                result.success(true)
            }

            "isInAppReviewSupported" -> {
                result.success(InAppReviewBridge.isSupported)
            }

            "requestInAppReview" -> {
                runOnUiThread {
                    InAppReviewBridge.requestReview(this) { launched ->
                        runOnUiThread { result.success(launched) }
                    }
                }
            }

            else -> result.notImplemented()
        }
    }

    private fun launchPickerForResult(
        intent: Intent,
        requestCode: Int,
        result: MethodChannel.Result
    ) {
        pendingResult = result
        try {
            @Suppress("DEPRECATION")
            startActivityForResult(intent, requestCode)
        } catch (e: ActivityNotFoundException) {
            pendingResult = null
            pendingSaveContent = null
            pendingSaveBytes = null
            result.error("NO_ACTIVITY", e.message ?: "No file picker available", null)
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        val link = extractDeepLink(intent)
        if (link != null) {
            if (eventSink == null) {
                initialDeepLink = link
            } else {
                emitEvent(mapOf("type" to "deep_link", "url" to link))
            }
        }
    }

    override fun onKeyDown(keyCode: Int, event: KeyEvent): Boolean {
        if (interceptVolumeKeys) {
            when (keyCode) {
                KeyEvent.KEYCODE_VOLUME_UP -> {
                    emitEvent(mapOf("type" to "volume_up"))
                    return true
                }
                KeyEvent.KEYCODE_VOLUME_DOWN -> {
                    emitEvent(mapOf("type" to "volume_down"))
                    return true
                }
            }
        }
        if (interceptMediaButtons) {
            when (keyCode) {
                KeyEvent.KEYCODE_HEADSETHOOK,
                KeyEvent.KEYCODE_MEDIA_PLAY_PAUSE,
                KeyEvent.KEYCODE_MEDIA_PLAY,
                KeyEvent.KEYCODE_MEDIA_PAUSE -> {
                    emitEvent(mapOf("type" to "media_play_pause"))
                    return true
                }
                KeyEvent.KEYCODE_MEDIA_NEXT -> {
                    emitEvent(mapOf("type" to "media_next"))
                    return true
                }
                KeyEvent.KEYCODE_MEDIA_PREVIOUS -> {
                    emitEvent(mapOf("type" to "media_previous"))
                    return true
                }
            }
        }
        return super.onKeyDown(keyCode, event)
    }

    @Suppress("DEPRECATION")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        val pending = pendingResult
        if (pending == null ||
            (requestCode != REQ_PICK_SAF_FOLDER &&
                requestCode != REQ_OPEN_TEXT_FILE &&
                requestCode != REQ_SAVE_TEXT_FILE &&
                requestCode != REQ_OPEN_BINARY_FILE &&
                requestCode != REQ_SAVE_BINARY_FILE)
        ) {
            super.onActivityResult(requestCode, resultCode, data)
            return
        }

        pendingResult = null
        val saveContent = pendingSaveContent
        pendingSaveContent = null
        val saveBytes = pendingSaveBytes
        pendingSaveBytes = null

        if (resultCode != Activity.RESULT_OK || data?.data == null) {
            pending.success(null)
            return
        }
        val uri = data.data!!

        val dataFlags = data.flags
        ioExecutor.execute {
            try {
                when (requestCode) {
                    REQ_PICK_SAF_FOLDER -> {
                        val flags = dataFlags and
                            (Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION)
                        contentResolver.takePersistableUriPermission(
                            uri,
                            if (flags != 0) flags else (Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION)
                        )
                        runOnUiThread { pending.success(uri.toString()) }
                    }

                    REQ_OPEN_TEXT_FILE -> {
                        val name = queryDisplayName(uri) ?: "imported.txt"
                        val isPdf = name.endsWith(".pdf", ignoreCase = true) ||
                            contentResolver.getType(uri)?.equals("application/pdf", ignoreCase = true) == true
                        if (isPdf) {
                            val bytes = readBytesFromUri(uri)
                            runOnUiThread { pending.success(mapOf("name" to name, "bytes" to bytes)) }
                        } else {
                            val text = readTextFromUri(uri)
                            runOnUiThread { pending.success(mapOf("name" to name, "content" to text)) }
                        }
                    }

                    REQ_SAVE_TEXT_FILE -> {
                        writeTextToUri(uri, saveContent ?: "")
                        runOnUiThread { pending.success(true) }
                    }

                    REQ_OPEN_BINARY_FILE -> {
                        val name = queryDisplayName(uri) ?: "songs.zip"
                        val bytes = readBytesFromUri(uri, maxBytes = 25 * 1024 * 1024)
                        runOnUiThread { pending.success(mapOf("name" to name, "bytes" to bytes)) }
                    }

                    REQ_SAVE_BINARY_FILE -> {
                        writeBytesToUri(uri, saveBytes ?: ByteArray(0))
                        runOnUiThread { pending.success(true) }
                    }
                }
            } catch (e: Exception) {
                runOnUiThread { pending.error("FILE_IO_ERROR", e.message, null) }
            }
        }
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray
    ) {
        if (requestCode == REQ_RECORD_AUDIO) {
            val pending = pendingMicResult
            pendingMicResult = null
            if (pending != null) {
                val granted = grantResults.isNotEmpty() &&
                    grantResults[0] == PackageManager.PERMISSION_GRANTED
                if (granted) {
                    startMicCaptureInternal(pendingMicSampleRate, pendingMicHopSize, pending)
                } else {
                    pending.success(mapOf("status" to "denied"))
                }
            }
            return
        }
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
    }

    private fun requestAndStartMicCapture(
        sampleRate: Int,
        hopSize: Int,
        result: MethodChannel.Result
    ) {
        if (checkSelfPermission(Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED) {
            startMicCaptureInternal(sampleRate, hopSize, result)
            return
        }
        pendingMicResult?.success(mapOf("status" to "denied"))
        pendingMicResult = result
        pendingMicSampleRate = sampleRate
        pendingMicHopSize = hopSize
        requestPermissions(arrayOf(Manifest.permission.RECORD_AUDIO), REQ_RECORD_AUDIO)
    }

    private fun startMicCaptureInternal(
        sampleRate: Int,
        hopSize: Int,
        result: MethodChannel.Result
    ) {
        stopMicCapture()
        try {
            val candidateRates = if (sampleRate == 48000) {
                listOf(48000, 44100)
            } else {
                listOf(sampleRate, 48000)
            }
            val sources = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                listOf(
                    MediaRecorder.AudioSource.MIC,
                    MediaRecorder.AudioSource.UNPROCESSED,
                    MediaRecorder.AudioSource.DEFAULT
                )
            } else {
                listOf(MediaRecorder.AudioSource.MIC, MediaRecorder.AudioSource.DEFAULT)
            }

            var recorder: AudioRecord? = null
            var chosenRate = sampleRate
            var chosenSource = MediaRecorder.AudioSource.MIC

            outer@ for (rate in candidateRates) {
                val minBuf = AudioRecord.getMinBufferSize(
                    rate,
                    AudioFormat.CHANNEL_IN_MONO,
                    AudioFormat.ENCODING_PCM_16BIT
                )
                if (minBuf <= 0) continue
                val bufferBytes = maxOf(minBuf * 2, hopSize * 8)

                for (src in sources) {
                    var candidate: AudioRecord? = null
                    try {
                        candidate = AudioRecord(
                            src,
                            rate,
                            AudioFormat.CHANNEL_IN_MONO,
                            AudioFormat.ENCODING_PCM_16BIT,
                            bufferBytes
                        )
                        if (candidate.state == AudioRecord.STATE_INITIALIZED) {
                            candidate.startRecording()
                            if (candidate.recordingState == AudioRecord.RECORDSTATE_RECORDING) {
                                recorder = candidate
                                chosenRate = rate
                                chosenSource = src
                                break@outer
                            }
                        }
                        candidate.release()
                    } catch (_: SecurityException) {
                        try {
                            candidate?.release()
                        } catch (_: Exception) {
                        }
                        result.success(mapOf("status" to "denied"))
                        return
                    } catch (e: Exception) {
                        Log.w(TUNER_LOG_TAG, "AudioRecord init failed src=$src rate=$rate: ${e.message}")
                        try {
                            candidate?.release()
                        } catch (_: Exception) {
                        }
                    }
                }
            }

            val activeRecorder = recorder
            if (activeRecorder == null) {
                Log.e(TUNER_LOG_TAG, "Failed to initialize AudioRecord on any source/rate")
                result.success(mapOf("status" to "error", "message" to "Failed to initialize microphone"))
                return
            }

            // Explicitly disable hardware voice NoiseSuppressor and AGC on this
            // recording session so sustained guitar notes are not filtered out
            // as stationary noise on Pixel and similar devices.
            val sessionId = activeRecorder.audioSessionId
            try {
                if (NoiseSuppressor.isAvailable()) {
                    micNoiseSuppressor = NoiseSuppressor.create(sessionId)?.apply {
                        enabled = false
                    }
                }
            } catch (_: Exception) {
            }
            try {
                if (AutomaticGainControl.isAvailable()) {
                    micAgc = AutomaticGainControl.create(sessionId)?.apply {
                        enabled = false
                    }
                }
            } catch (_: Exception) {
            }

            val sessionFlag = AtomicBoolean(true)
            micSessionRunning = sessionFlag
            micRecord = activeRecorder
            Log.i(
                TUNER_LOG_TAG,
                "AudioRecord started src=$chosenSource rate=$chosenRate hop=$hopSize sessionId=$sessionId ns=${micNoiseSuppressor?.enabled} agc=${micAgc?.enabled} channelReady=${micPcmChannel != null}"
            )

            val thread = Thread({
                try {
                    Process.setThreadPriority(Process.THREAD_PRIORITY_AUDIO)
                } catch (_: Exception) {
                }
                val shortBuf = ShortArray(hopSize)
                var framesSent = 0L
                var lastLogNs = System.nanoTime()
                var maxPeak = 0
                while (sessionFlag.get()) {
                    val read = try {
                        activeRecorder.read(shortBuf, 0, hopSize)
                    } catch (e: Exception) {
                        Log.e(TUNER_LOG_TAG, "AudioRecord.read exception: ${e.message}")
                        -1
                    }
                    if (read > 0) {
                        // Flutter DartMessenger.send() reads directBuf.position()
                        // as the payload length, so do NOT flip() or rewind().
                        val directBuf = ByteBuffer.allocateDirect(read * 2)
                            .order(ByteOrder.LITTLE_ENDIAN)
                        for (i in 0 until read) {
                            val s = shortBuf[i]
                            val absS = if (s == Short.MIN_VALUE) 32767 else kotlin.math.abs(s.toInt())
                            if (absS > maxPeak) maxPeak = absS
                            directBuf.putShort(s)
                        }
                        framesSent++
                        val nowNs = System.nanoTime()
                        if (framesSent == 1L || nowNs - lastLogNs >= 2_000_000_000L) {
                            lastLogNs = nowNs
                            val silenced = try {
                                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                                    activeRecorder.activeRecordingConfiguration?.isClientSilenced
                                } else {
                                    null
                                }
                            } catch (_: Exception) {
                                null
                            }
                            Log.i(
                                TUNER_LOG_TAG,
                                "PCM hop #$framesSent samples=$read bytes=${directBuf.position()} peak=$maxPeak/32767 silenced=$silenced channel=${micPcmChannel != null}"
                            )
                            maxPeak = 0
                        }
                        runOnUiThread {
                            if (!sessionFlag.get()) return@runOnUiThread
                            try {
                                micPcmChannel?.send(directBuf)
                            } catch (e: Exception) {
                                Log.w(TUNER_LOG_TAG, "micPcmChannel.send failed: ${e.message}")
                            }
                        }
                    } else if (read < 0) {
                        Log.e(TUNER_LOG_TAG, "AudioRecord.read returned error=$read; stopping capture")
                        break
                    }
                }
                Log.i(TUNER_LOG_TAG, "SongbookMicCapture thread exited after $framesSent hops")
            }, "SongbookMicCapture")
            micThread = thread
            thread.start()

            result.success(mapOf("status" to "started", "sampleRate" to chosenRate))
        } catch (e: Exception) {
            Log.e(TUNER_LOG_TAG, "startMicCaptureInternal error: ${e.message}", e)
            stopMicCapture()
            result.success(mapOf("status" to "error", "message" to (e.message ?: "Microphone error")))
        }
    }

    private fun stopMicCapture() {
        val flag = micSessionRunning
        micSessionRunning = null
        flag?.set(false)

        val rec = micRecord
        micRecord = null
        if (rec != null) {
            try {
                rec.stop()
            } catch (_: Exception) {
            }
        }

        // Wait for capture thread to exit AudioRecord.read() before releasing
        // native AudioRecord and AudioEffects.
        val t = micThread
        micThread = null
        if (t != null && t !== Thread.currentThread()) {
            try {
                t.interrupt()
                t.join(300L)
            } catch (_: Exception) {
            }
        }

        val ns = micNoiseSuppressor
        micNoiseSuppressor = null
        try {
            ns?.release()
        } catch (_: Exception) {
        }
        val agc = micAgc
        micAgc = null
        try {
            agc?.release()
        } catch (_: Exception) {
        }
        if (rec != null) {
            try {
                rec.release()
            } catch (_: Exception) {
            }
        }
    }

    override fun onDestroy() {
        pendingMicResult = null
        stopMicCapture()
        stopActiveChordTrack()
        updateMediaSession(false)
        ioExecutor.shutdownNow()
        audioExecutor.shutdownNow()
        super.onDestroy()
    }

    private fun updateMediaSession(enabled: Boolean) {
        if (!enabled) {
            mediaSession?.isActive = false
            mediaSession?.release()
            mediaSession = null
            return
        }
        if (mediaSession != null) return
        val session = MediaSession(this, "SongbookMediaSession")
        session.setCallback(object : MediaSession.Callback() {
            override fun onMediaButtonEvent(mediaButtonIntent: Intent): Boolean {
                val keyEvent: KeyEvent? = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                    mediaButtonIntent.getParcelableExtra(Intent.EXTRA_KEY_EVENT, KeyEvent::class.java)
                } else {
                    @Suppress("DEPRECATION")
                    mediaButtonIntent.getParcelableExtra(Intent.EXTRA_KEY_EVENT)
                }
                if (keyEvent?.action == KeyEvent.ACTION_DOWN) {
                    when (keyEvent.keyCode) {
                        KeyEvent.KEYCODE_HEADSETHOOK,
                        KeyEvent.KEYCODE_MEDIA_PLAY_PAUSE,
                        KeyEvent.KEYCODE_MEDIA_PLAY,
                        KeyEvent.KEYCODE_MEDIA_PAUSE -> {
                            emitEvent(mapOf("type" to "media_play_pause"))
                            return true
                        }
                        KeyEvent.KEYCODE_MEDIA_NEXT -> {
                            emitEvent(mapOf("type" to "media_next"))
                            return true
                        }
                        KeyEvent.KEYCODE_MEDIA_PREVIOUS -> {
                            emitEvent(mapOf("type" to "media_previous"))
                            return true
                        }
                    }
                }
                return super.onMediaButtonEvent(mediaButtonIntent)
            }

            override fun onPlay() {
                emitEvent(mapOf("type" to "media_play_pause"))
            }

            override fun onPause() {
                emitEvent(mapOf("type" to "media_play_pause"))
            }

            override fun onSkipToNext() {
                emitEvent(mapOf("type" to "media_next"))
            }

            override fun onSkipToPrevious() {
                emitEvent(mapOf("type" to "media_previous"))
            }
        })
        val state = PlaybackState.Builder()
            .setActions(
                PlaybackState.ACTION_PLAY or
                    PlaybackState.ACTION_PAUSE or
                    PlaybackState.ACTION_PLAY_PAUSE or
                    PlaybackState.ACTION_SKIP_TO_NEXT or
                    PlaybackState.ACTION_SKIP_TO_PREVIOUS
            )
            .setState(PlaybackState.STATE_PAUSED, 0L, 1.0f)
            .build()
        session.setPlaybackState(state)
        session.isActive = true
        mediaSession = session
    }

    private fun extractDeepLink(intent: Intent?): String? {
        if (intent == null) return null
        if (intent.action == Intent.ACTION_VIEW) {
            return intent.dataString
        }
        return null
    }

    private fun emitEvent(payload: Map<String, Any?>) {
        runOnUiThread {
            eventSink?.success(payload)
        }
    }

    private fun findSafChildUri(treeUri: Uri, filename: String): Uri? {
        val parentDocId = DocumentsContract.getTreeDocumentId(treeUri)
        val childrenUri = DocumentsContract.buildChildDocumentsUriUsingTree(treeUri, parentDocId)
        val projection = arrayOf(
            DocumentsContract.Document.COLUMN_DOCUMENT_ID,
            DocumentsContract.Document.COLUMN_DISPLAY_NAME
        )
        contentResolver.query(childrenUri, projection, null, null, null)?.use { cursor ->
            while (cursor.moveToNext()) {
                val docId = cursor.getString(0)
                val name = cursor.getString(1)
                if (name == filename) {
                    return DocumentsContract.buildDocumentUriUsingTree(treeUri, docId)
                }
            }
        }
        return null
    }

    private fun writeSafDocument(
        treeUri: Uri,
        filename: String,
        content: String,
        mimeType: String
    ) {
        val parentDocId = DocumentsContract.getTreeDocumentId(treeUri)
        val parentDocUri = DocumentsContract.buildDocumentUriUsingTree(treeUri, parentDocId)
        val existingUri = findSafChildUri(treeUri, filename)
        // Mirror previous backup into `.bak` before overwriting so a crash mid-write cannot leave 0 bytes.
        if (existingUri != null) {
            try {
                val previous = readTextFromUri(existingUri)
                if (previous.isNotBlank()) {
                    val bakName = "$filename.bak"
                    val bakUri = findSafChildUri(treeUri, bakName)
                        ?: DocumentsContract.createDocument(contentResolver, parentDocUri, mimeType, bakName)
                    if (bakUri != null) {
                        writeTextToUri(bakUri, previous)
                    }
                }
            } catch (_: Exception) {
                // Best-effort safety mirror; proceed with primary write.
            }
        }
        val targetUri = existingUri
            ?: DocumentsContract.createDocument(
                contentResolver,
                parentDocUri,
                mimeType,
                filename
            ) ?: throw IllegalStateException("Failed to create SAF document $filename")
        writeTextToUri(targetUri, content)
    }

    private fun readSafDocument(treeUri: Uri, filename: String): String? {
        val targetUri = findSafChildUri(treeUri, filename) ?: return null
        return readTextFromUri(targetUri)
    }

    private fun readBytesFromUri(uri: Uri, maxBytes: Int = 4 * 1024 * 1024): ByteArray {
        contentResolver.openInputStream(uri)?.use { stream ->
            val out = ByteArrayOutputStream()
            val buf = ByteArray(8192)
            var total = 0
            while (true) {
                val read = stream.read(buf)
                if (read <= 0) break
                total += read
                if (total > maxBytes) {
                    throw IllegalStateException("File exceeds ${maxBytes / (1024 * 1024)} MB import limit")
                }
                out.write(buf, 0, read)
            }
            return out.toByteArray()
        }
        throw IllegalStateException("Could not open input stream for $uri")
    }

    private fun playSynthesizedStrumTone(strokeType: String) {
        audioExecutor.execute {
            var track: AudioTrack? = null
            try {
                val sampleRate = 22050
                val durationMs = when (strokeType) {
                    "mute" -> 42
                    "up" -> 75
                    else -> 95
                }
                val numSamples = (sampleRate * durationMs) / 1000
                val pcm = ShortArray(numSamples)
                val baseFreq = when (strokeType) {
                    "mute" -> 160.0
                    "up" -> 440.0
                    else -> 220.0
                }
                val harmonicFreq = when (strokeType) {
                    "mute" -> 310.0
                    "up" -> 659.25
                    else -> 329.63
                }
                val decay = if (strokeType == "mute") 38.0 else 18.0
                for (i in 0 until numSamples) {
                    val t = i.toDouble() / sampleRate
                    val env = exp(-decay * t)
                    val wave = 0.65 * sin(2.0 * PI * baseFreq * t) +
                        0.35 * sin(2.0 * PI * harmonicFreq * t)
                    pcm[i] = (wave * env * 14000.0).toInt().coerceIn(-32767, 32767).toShort()
                }
                val minBuf = AudioTrack.getMinBufferSize(
                    sampleRate,
                    AudioFormat.CHANNEL_OUT_MONO,
                    AudioFormat.ENCODING_PCM_16BIT
                )
                val bufferBytes = maxOf(numSamples * 2, if (minBuf > 0) minBuf else numSamples * 2)
                val paddedSamples = bufferBytes / 2
                val paddedPcm = if (paddedSamples > pcm.size) pcm.copyOf(paddedSamples) else pcm
                track = AudioTrack.Builder()
                    .setAudioAttributes(
                        AudioAttributes.Builder()
                            .setUsage(AudioAttributes.USAGE_MEDIA)
                            .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                            .build()
                    )
                    .setAudioFormat(
                        AudioFormat.Builder()
                            .setEncoding(AudioFormat.ENCODING_PCM_16BIT)
                            .setSampleRate(sampleRate)
                            .setChannelMask(AudioFormat.CHANNEL_OUT_MONO)
                            .build()
                    )
                    .setBufferSizeInBytes(bufferBytes)
                    .setTransferMode(AudioTrack.MODE_STATIC)
                    .build()
                track.write(paddedPcm, 0, paddedPcm.size)
                track.play()
                Thread.sleep(durationMs.toLong() + 25L)
                track.stop()
            } catch (_: Exception) {
                // Ignore audio output errors on headless/muted devices.
            } finally {
                try {
                    track?.release()
                } catch (_: Exception) {
                }
            }
        }
    }

    @Volatile
    private var activeChordTrack: AudioTrack? = null

    private fun stopActiveChordTrack() {
        val prev = activeChordTrack
        activeChordTrack = null
        if (prev != null) {
            try {
                prev.stop()
            } catch (_: Exception) {
            }
            try {
                prev.release()
            } catch (_: Exception) {
            }
        }
    }

    private fun playPcm16Audio(pcm16: ByteArray, sampleRate: Int) {
        audioExecutor.execute {
            var track: AudioTrack? = null
            try {
                stopActiveChordTrack()
                val minBuf = AudioTrack.getMinBufferSize(
                    sampleRate,
                    AudioFormat.CHANNEL_OUT_MONO,
                    AudioFormat.ENCODING_PCM_16BIT
                )
                val bufferBytes = maxOf(pcm16.size, if (minBuf > 0) minBuf else pcm16.size)
                val padded = if (bufferBytes > pcm16.size) pcm16.copyOf(bufferBytes) else pcm16
                track = AudioTrack.Builder()
                    .setAudioAttributes(
                        AudioAttributes.Builder()
                            .setUsage(AudioAttributes.USAGE_MEDIA)
                            .setContentType(AudioAttributes.CONTENT_TYPE_MUSIC)
                            .build()
                    )
                    .setAudioFormat(
                        AudioFormat.Builder()
                            .setEncoding(AudioFormat.ENCODING_PCM_16BIT)
                            .setSampleRate(sampleRate)
                            .setChannelMask(AudioFormat.CHANNEL_OUT_MONO)
                            .build()
                    )
                    .setBufferSizeInBytes(bufferBytes)
                    .setTransferMode(AudioTrack.MODE_STATIC)
                    .build()
                activeChordTrack = track
                track.write(padded, 0, padded.size)
                track.play()
                val durationMs = ((pcm16.size / 2) * 1000L) / maxOf(sampleRate, 8000)
                Thread.sleep(durationMs + 40L)
                if (activeChordTrack === track) {
                    stopActiveChordTrack()
                }
            } catch (_: Exception) {
                if (track != null && activeChordTrack === track) {
                    stopActiveChordTrack()
                }
            }
        }
    }

    private fun readTextFromUri(uri: Uri): String {
        contentResolver.openInputStream(uri)?.use { stream ->
            BufferedReader(InputStreamReader(stream, Charsets.UTF_8)).use { reader ->
                return reader.readText()
            }
        }
        throw IllegalStateException("Could not open input stream for $uri")
    }

    private fun writeTextToUri(uri: Uri, content: String) {
        contentResolver.openOutputStream(uri, "wt")?.use { stream ->
            OutputStreamWriter(stream, Charsets.UTF_8).use { writer ->
                writer.write(content)
                writer.flush()
            }
        } ?: throw IllegalStateException("Could not open output stream for $uri")
    }

    private fun writeBytesToUri(uri: Uri, bytes: ByteArray) {
        contentResolver.openOutputStream(uri, "wt")?.use { stream ->
            stream.write(bytes)
            stream.flush()
        } ?: throw IllegalStateException("Could not open output stream for $uri")
    }

    private fun queryDisplayName(uri: Uri): String? {
        contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use { cursor ->
            if (cursor.moveToFirst()) {
                return cursor.getString(0)
            }
        }
        return null
    }
}
