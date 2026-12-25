package com.pagely.pagely

import android.content.ActivityNotFoundException
import android.content.Intent
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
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
    }
}
