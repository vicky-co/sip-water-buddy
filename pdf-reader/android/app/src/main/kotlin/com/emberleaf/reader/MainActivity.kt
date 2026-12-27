package com.emberleaf.reader

import android.Manifest
import android.app.NotificationManager
import android.content.ActivityNotFoundException
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.os.Bundle
import android.provider.Settings
import android.view.WindowManager
import android.speech.RecognitionListener
import android.speech.RecognizerIntent
import android.speech.SpeechRecognizer
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

private const val MICROPHONE = 1

class MainActivity : FlutterActivity() {
    private var voice: MethodChannel? = null
    private var focused = false
    private var silenced = false // by this app, so it may undo it
    private var recognizer: SpeechRecognizer? = null
    private var listening: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "pagely/claude_app")
            .setMethodCallHandler { call, result ->
                if (call.method != "share") return@setMethodCallHandler result.notImplemented()
                // Addressed to the Claude app alone, so no other app is offered the text.
                val intent = Intent(Intent.ACTION_SEND)
                    .setType("text/plain")
                    .setPackage("com.anthropic.claude")
                    .putExtra(Intent.EXTRA_TEXT, call.arguments as String)
                try {
                    startActivity(intent)
                    result.success(true)
                } catch (e: ActivityNotFoundException) {
                    result.success(false)
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "pagely/focus")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "set" -> {
                        focused = call.arguments as Boolean
                        if (focused) {
                            window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                        } else {
                            window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                        }
                        quieten(focused)
                        result.success(notifications.isNotificationPolicyAccessGranted)
                    }
                    "askAccess" -> {
                        startActivity(Intent(Settings.ACTION_NOTIFICATION_POLICY_ACCESS_SETTINGS))
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }

        voice = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "pagely/voice")
        voice!!.setMethodCallHandler { call, result ->
            when (call.method) {
                "listen" -> {
                    finish(error = "failed") // any earlier one
                    listening = result
                    if (checkSelfPermission(Manifest.permission.RECORD_AUDIO) ==
                        PackageManager.PERMISSION_GRANTED
                    ) {
                        listen()
                    } else {
                        requestPermissions(arrayOf(Manifest.permission.RECORD_AUDIO), MICROPHONE)
                    }
                }
                "stop" -> {
                    recognizer?.stopListening()
                    result.success(null)
                }
                "cancel" -> {
                    finish(text = "")
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    private val notifications: NotificationManager
        get() = getSystemService(NotificationManager::class.java)

    /** Do Not Disturb, only if it was off, and only undone if set here. */
    private fun quieten(on: Boolean) {
        if (!notifications.isNotificationPolicyAccessGranted) return
        if (on && notifications.currentInterruptionFilter ==
            NotificationManager.INTERRUPTION_FILTER_ALL
        ) {
            notifications.setInterruptionFilter(NotificationManager.INTERRUPTION_FILTER_PRIORITY)
            silenced = true
        } else if (!on && silenced) {
            notifications.setInterruptionFilter(NotificationManager.INTERRUPTION_FILTER_ALL)
            silenced = false
        }
    }

    override fun onResume() {
        super.onResume()
        if (focused) quieten(true)
    }

    override fun onPause() {
        quieten(false)
        super.onPause()
    }

    override fun onRequestPermissionsResult(
        requestCode: Int, permissions: Array<out String>, grantResults: IntArray
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode != MICROPHONE || listening == null) return
        if (grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED) listen()
        else finish(error = "denied")
    }

    /** Only ever the on-device recogniser, so speech does not leave the phone. */
    private fun listen() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S ||
            !SpeechRecognizer.isOnDeviceRecognitionAvailable(this)
        ) {
            return finish(error = "unavailable")
        }
        val speech = SpeechRecognizer.createOnDeviceSpeechRecognizer(this)
        recognizer = speech
        speech.setRecognitionListener(object : RecognitionListener {
            override fun onPartialResults(partial: Bundle?) {
                heard(partial)?.let { voice?.invokeMethod("partial", it) }
            }

            override fun onResults(results: Bundle?) = finish(text = heard(results) ?: "")

            override fun onError(error: Int) = finish(
                error = when (error) {
                    SpeechRecognizer.ERROR_NO_MATCH,
                    SpeechRecognizer.ERROR_SPEECH_TIMEOUT -> "silence"
                    SpeechRecognizer.ERROR_INSUFFICIENT_PERMISSIONS -> "denied"
                    12, 13 -> "language" // not supported, or not downloaded
                    else -> "failed"
                }
            )

            override fun onReadyForSpeech(params: Bundle?) {}
            override fun onBeginningOfSpeech() {}
            override fun onRmsChanged(rmsdB: Float) {}
            override fun onBufferReceived(buffer: ByteArray?) {}
            override fun onEndOfSpeech() {}
            override fun onEvent(eventType: Int, params: Bundle?) {}
        })
        speech.startListening(
            Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH)
                .putExtra(
                    RecognizerIntent.EXTRA_LANGUAGE_MODEL,
                    RecognizerIntent.LANGUAGE_MODEL_FREE_FORM
                )
                .putExtra(RecognizerIntent.EXTRA_PARTIAL_RESULTS, true)
        )
    }

    private fun heard(bundle: Bundle?) =
        bundle?.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION)?.firstOrNull()

    private fun finish(text: String? = null, error: String? = null) {
        recognizer?.destroy()
        recognizer = null
        val result = listening ?: return
        listening = null
        if (error != null) result.error(error, null, null) else result.success(text)
    }

    override fun onDestroy() {
        finish(text = "")
        super.onDestroy()
    }
}
