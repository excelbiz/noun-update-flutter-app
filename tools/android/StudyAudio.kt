package com.nounupdate.noun_update_student_app

import android.content.Context
import android.media.AudioManager
import android.media.ToneGenerator
import android.os.Handler
import android.os.Looper
import android.speech.tts.TextToSpeech
import android.speech.tts.UtteranceProgressListener
import io.flutter.plugin.common.MethodChannel
import java.util.Locale

internal class StudyAudio(private val context: Context) {
    private var speech: TextToSpeech? = null
    private var initialising = false
    private var generation = 0
    private val main = Handler(Looper.getMainLooper())
    var onReaderEvent: ((String, String) -> Unit)? = null
    private var tone: ToneGenerator? = null

    private fun withEngine(ready: (TextToSpeech?) -> Unit) {
        if (initialising) { ready(null); return }
        val engine = speech
        if (engine != null) {
            ready(engine)
            return
        }
        initialising = true
        speech = TextToSpeech(context.applicationContext) { status ->
            main.post {
                initialising = false
                val fresh = speech
                if (status != TextToSpeech.SUCCESS || fresh == null) {
                    fresh?.shutdown()
                    speech = null
                    ready(null)
                } else {
                    fresh.setOnUtteranceProgressListener(object : UtteranceProgressListener() {
                        override fun onStart(id: String) { report(id, "speaking") }
                        override fun onDone(id: String) { report(id, "finished") }
                        override fun onStop(id: String, interrupted: Boolean) { report(id, "stopped") }
                        @Deprecated("Called by older speech engines")
                        override fun onError(id: String) { report(id, "error") }
                        override fun onError(id: String, errorCode: Int) { report(id, "error") }
                    })
                    ready(fresh)
                }
            }
        }
    }

    private fun report(id: String, state: String) {
        if (id.startsWith("nu-reader-")) main.post { onReaderEvent?.invoke(id, state) }
    }

    private fun englishVoice(engine: TextToSpeech, nigeriaOnly: Boolean) = engine.voices.orEmpty()
            .filter { !it.isNetworkConnectionRequired && it.locale.language == "en" && !it.features.orEmpty().contains("notInstalled") }
            .filter { !nigeriaOnly || it.locale.country == "NG" }
            .maxByOrNull { if (it.locale.country == "NG") 3 else if (it.locale == Locale.UK) 2 else 1 }

    fun speak(text: String, result: MethodChannel.Result) {
        val playback = ++generation
        withEngine { engine -> result.success(engine != null && playback == generation && queue(engine, text)) }
    }

    fun readSegment(text: String, id: String, rate: Double, nigeriaOnly: Boolean, result: MethodChannel.Result) {
        if (text.isBlank() || text.length > 1000 || !id.matches(Regex("nu-reader-[a-f0-9-]{1,60}"))) {
            result.success(null)
            return
        }
        val playback = ++generation
        withEngine { engine ->
            val voice = if (engine != null && playback == generation) englishVoice(engine, nigeriaOnly) else null
            if (engine == null || voice == null || engine.setVoice(voice) == TextToSpeech.ERROR) {
                result.success(null)
                return@withEngine
            }
            engine.setSpeechRate(rate.coerceIn(.65, 1.3).toFloat())
            val spoken = engine.speak(text, TextToSpeech.QUEUE_FLUSH, null, id)
            result.success(if (spoken == TextToSpeech.SUCCESS) voice.locale.toLanguageTag() else null)
        }
    }

    private fun queue(engine: TextToSpeech, text: String): Boolean {
        val voice = englishVoice(engine, false) ?: return false
        if (engine.setVoice(voice) == TextToSpeech.ERROR) return false
        engine.setSpeechRate(0.92f)
        engine.stop()
        var added = false
        for (part in text.trim().take(16000).split(Regex("(?<=[.!?])\\s+|\\n+")).flatMap { it.chunked(900) }) {
            if (part.isBlank()) continue
            if (engine.speak(part, TextToSpeech.QUEUE_ADD, null, "noun-study-${part.hashCode()}") == TextToSpeech.SUCCESS) {
                added = true
            }
        }
        return added
    }

    fun cue(success: Boolean) {
        runCatching {
            val player = tone ?: ToneGenerator(AudioManager.STREAM_MUSIC, 38).also { tone = it }
            player.startTone(if (success) ToneGenerator.TONE_PROP_ACK else ToneGenerator.TONE_PROP_NACK, 155)
        }
    }

    fun stop() {
        generation++
        speech?.stop()
        tone?.stopTone()
    }

    fun close() {
        stop()
        speech?.shutdown()
        speech = null
        onReaderEvent = null
        tone?.release()
        tone = null
    }
}
