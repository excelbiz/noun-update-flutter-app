package com.nounupdate.noun_update_student_app

import android.Manifest
import android.app.Activity
import android.content.Intent
import android.content.pm.PackageManager
import android.media.MediaRecorder
import android.os.Build
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {
    private val studyAudio by lazy { StudyAudio(this) }
    private val secureReaders = mutableSetOf<String>()
    private val microphoneRequest = 2401
    private val audioFileRequest = 2402
    private val notificationRequest = 2403
    private var notificationResult: MethodChannel.Result? = null
    private var notificationChannel: MethodChannel? = null
    private val maxAttachmentBytes = 12L * 1024 * 1024
    private var microphoneResult: MethodChannel.Result? = null
    private var pickerResult: MethodChannel.Result? = null
    private var recorder: MediaRecorder? = null
    private var recordingFile: File? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        MethodChannel(messenger, "nounupdate/app_info").setMethodCallHandler { call, result ->
            if (call.method == "version") {
                @Suppress("DEPRECATION")
                val version = packageManager.getPackageInfo(packageName, 0).versionName
                result.success(version)
            } else result.notImplemented()
        }
        MethodChannel(messenger, "nounupdate/protected_reader").setMethodCallHandler { call, result ->
            val lease = call.arguments as? String ?: "reader"
            when (call.method) {
                "protect" -> {
                    secureReaders.add(lease)
                    window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
                    result.success(null)
                }
                "release" -> {
                    secureReaders.remove(lease)
                    if (secureReaders.isEmpty()) window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
        val studyChannel = MethodChannel(messenger, "nounupdate/study_audio")
        studyAudio.onReaderEvent = { id, state -> studyChannel.invokeMethod("readerState", mapOf("id" to id, "state" to state)) }
        studyChannel.setMethodCallHandler { call, result ->
            when (call.method) {
                "speak" -> studyAudio.speak(call.arguments as? String ?: "", result)
                "readSegment" -> studyAudio.readSegment(call.argument<String>("text").orEmpty(),
                    call.argument<String>("id").orEmpty(), call.argument<Double>("rate") ?: 1.0,
                    call.argument<Boolean>("nigeriaOnly") ?: false, result)
                "voiceSettings" -> {
                    val opened = runCatching { startActivity(android.content.Intent("com.android.settings.TTS_SETTINGS")) }.isSuccess
                    if (!opened) runCatching { startActivity(android.content.Intent(android.provider.Settings.ACTION_SETTINGS)) }
                    result.success(null)
                }
                "cue" -> { studyAudio.cue(call.arguments == true); result.success(null) }
                "stop" -> { studyAudio.stop(); result.success(null) }
                else -> result.notImplemented()
            }
        }
        notificationChannel = MethodChannel(messenger, "nounupdate/device_notifications").apply {
            setMethodCallHandler { call, result ->
                when (call.method) {
                    "consumeReminder" -> result.success(takeReminderIntent(intent))
                    "request" -> requestNotifications(result)
                    "setEnabled" -> {
                        StudyReminders.setEnabled(this@MainActivity, call.arguments == true)
                        result.success(null)
                    }
                    "schedule" -> {
                        val rows = call.arguments as? List<*> ?: emptyList<Any?>()
                        val reminders = rows.filterIsInstance<Map<*, *>>().map { row ->
                            mapOf("id" to row["id"], "title" to row["title"], "due" to row["due"])
                        }
                        StudyReminders.replace(this@MainActivity, reminders)
                        result.success(null)
                    }
                    "test" -> result.success(StudyReminders.show(
                        this@MainActivity, "test", "NOUN Update notifications are on",
                        "Your study reminders can now appear here. Tap to open your reminders."
                    ))
                    else -> result.notImplemented()
                }
            }
        }
        MethodChannel(messenger, "nounupdate/community_media").setMethodCallHandler { call, result ->
            when (call.method) {
                "storagePath" -> result.success(noBackupFilesDir.absolutePath)
                "pickAudio" -> pickAudio(result)
                "microphonePermission" -> requestMicrophone(result)
                "startVoice" -> startVoiceRecording(result)
                "stopVoice" -> result.success(finishVoiceRecording(keep = true))
                "pauseVoice" -> changeRecordingPause(paused = true, result = result)
                "resumeVoice" -> changeRecordingPause(paused = false, result = result)
                "voiceLevel" -> result.success(runCatching { recorder?.maxAmplitude }.getOrNull())
                "cancelVoice" -> {
                    finishVoiceRecording(keep = false)
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun takeReminderIntent(intent: Intent?): Boolean {
        if (intent?.action != StudyReminders.openAction(this)) return false
        intent.action = null
        return true
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        val channel = notificationChannel
        if (channel != null && takeReminderIntent(intent)) channel.invokeMethod("openReminder", null)
    }

    private fun requestNotifications(result: MethodChannel.Result) {
        if (Build.VERSION.SDK_INT < 33 || StudyReminders.permitted(this)) {
            result.success(StudyReminders.permitted(this))
        } else if (notificationResult != null) {
            result.success(false)
        } else {
            notificationResult = result
            requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), notificationRequest)
        }
    }

    private fun requestMicrophone(result: MethodChannel.Result) {
        if (microphoneResult != null) {
            result.error("RECORDING_BUSY", "The microphone permission request is open.", null)
        } else if (checkSelfPermission(Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED) {
            result.success(true)
        } else {
            microphoneResult = result
            requestPermissions(arrayOf(Manifest.permission.RECORD_AUDIO), microphoneRequest)
        }
    }

    @Suppress("DEPRECATION")
    private fun startVoiceRecording(result: MethodChannel.Result) {
        if (recorder != null) {
            result.error("RECORDING_BUSY", "A recording is already in progress.", null)
            return
        }
        if (checkSelfPermission(Manifest.permission.RECORD_AUDIO) != PackageManager.PERMISSION_GRANTED) {
            result.success(false)
            return
        }
        try {
            val file = File.createTempFile("noun-voice-", ".m4a", cacheDir)
            recordingFile = file
            val media = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) MediaRecorder(this) else MediaRecorder()
            recorder = media
            media.setAudioSource(MediaRecorder.AudioSource.MIC)
            media.setOutputFormat(MediaRecorder.OutputFormat.MPEG_4)
            media.setAudioEncoder(MediaRecorder.AudioEncoder.AAC)
            media.setAudioEncodingBitRate(64000)
            media.setMaxDuration(125000)
            media.setMaxFileSize(2L * 1024 * 1024)
            media.setOutputFile(file.absolutePath)
            media.prepare()
            media.start()
            result.success(true)
        } catch (_: Exception) {
            finishVoiceRecording(keep = false)
            result.error("RECORDING_UNAVAILABLE", "Could not start the microphone.", null)
        }
    }

    private fun changeRecordingPause(paused: Boolean, result: MethodChannel.Result) {
        val media = recorder
        if (media == null || Build.VERSION.SDK_INT < Build.VERSION_CODES.N) {
            result.success(false)
            return
        }
        val changed = runCatching { if (paused) media.pause() else media.resume() }.isSuccess
        result.success(changed)
    }

    private fun finishVoiceRecording(keep: Boolean): String? {
        val media = recorder
        val file = recordingFile
        recorder = null
        recordingFile = null
        var finished = false
        if (media != null) {
            try {
                media.stop()
                finished = true
            } catch (_: RuntimeException) {
                // A very short recording can end before Android writes a usable file.
            } finally {
                media.release()
            }
        }
        if (keep && finished && file != null && file.length() > 0) return file.absolutePath
        file?.delete()
        return null
    }

    @Deprecated("Uses the platform activity result to open an audio document.")
    private fun pickAudio(result: MethodChannel.Result) {
        if (pickerResult != null) {
            result.error("PICKER_BUSY", "An audio picker is already open.", null)
            return
        }
        pickerResult = result
        try {
            startActivityForResult(Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                addCategory(Intent.CATEGORY_OPENABLE)
                type = "audio/*"
            }, audioFileRequest)
        } catch (_: Exception) {
            pickerResult = null
            result.error("PICKER_UNAVAILABLE", "The device could not open the audio picker.", null)
        }
    }

    @Deprecated("Uses the platform permission result for voice recording.")
    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == notificationRequest) {
            notificationResult?.success(StudyReminders.permitted(this))
            notificationResult = null
            return
        }
        if (requestCode != microphoneRequest) return
        val result = microphoneResult ?: return
        microphoneResult = null
        result.success(grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED)
    }

    @Deprecated("Uses the platform activity result to open an audio document.")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != audioFileRequest) return
        val result = pickerResult ?: return
        pickerResult = null
        val uri = data?.data
        if (resultCode != Activity.RESULT_OK || uri == null) {
            result.success(null)
            return
        }
        Thread {
            var file: File? = null
            try {
                val picked = File.createTempFile("noun-audio-", ".part", cacheDir)
                file = picked
                contentResolver.openInputStream(uri)?.use { input ->
                    picked.outputStream().use { output ->
                        val buffer = ByteArray(16384)
                        var total = 0L
                        while (true) {
                            val count = input.read(buffer)
                            if (count <= 0) break
                            total += count
                            if (total > maxAttachmentBytes) throw IllegalArgumentException("Audio too large")
                            output.write(buffer, 0, count)
                        }
                    }
                }
                if (picked.length() == 0L) throw IllegalArgumentException("Audio empty")
                val path = picked.absolutePath
                runOnUiThread { result.success(path) }
            } catch (_: Exception) {
                file?.delete()
                runOnUiThread { result.error("AUDIO_FILE", "Choose an audio file smaller than 12 MB.", null) }
            }
        }.start()
    }

    override fun onStop() {
        studyAudio.stop()
        finishVoiceRecording(keep = false)
        super.onStop()
    }
    override fun onDestroy() {
        studyAudio.close()
        super.onDestroy()
    }
}
