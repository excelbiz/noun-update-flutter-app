package com.nounupdate.noun_update_student_app

import android.content.Context
import android.media.AudioManager
import android.media.ToneGenerator
import android.speech.tts.TextToSpeech
import io.flutter.plugin.common.MethodChannel
import java.util.Locale

internal class StudyAudio(private val context: Context) {
    private var speech: TextToSpeech? = null
    private var initialising = false
    private var tone: ToneGenerator? = null

    fun speak(text: String, result: MethodChannel.Result) {
        if (text.isBlank() || initialising) {
            result.success(false)
            return
        }
        val engine = speech
        if (engine != null) {
            result.success(queue(engine, text))
            return
        }
        initialising = true
        speech = TextToSpeech(context.applicationContext) { status ->
            initialising = false
            val ready = speech
            val available = status == TextToSpeech.SUCCESS && ready != null && queue(ready, text)
            if (!available) {
                ready?.shutdown()
                speech = null
            }
            result.success(available)
        }
    }

    private fun queue(engine: TextToSpeech, text: String): Boolean {
        val voice = engine.voices.orEmpty()
            .filter { !it.isNetworkConnectionRequired && it.locale.language == "en" && !it.features.orEmpty().contains("notInstalled") }
            .maxByOrNull { if (it.locale.country == "NG") 3 else if (it.locale == Locale.UK) 2 else 1 }
            ?: return false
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
        speech?.stop()
        tone?.stopTone()
    }

    fun close() {
        stop()
        speech?.shutdown()
        speech = null
        tone?.release()
        tone = null
    }
}
