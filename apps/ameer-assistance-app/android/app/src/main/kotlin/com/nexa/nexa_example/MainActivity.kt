package com.nexa.nexa_example

import android.content.Context
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.FlutterEngineCache
import io.flutter.embedding.engine.dart.DartExecutor
import io.flutter.plugin.common.MethodChannel

/**
 * One Flutter engine for the life of the process, kept when the activity is
 * destroyed: reopening the app continues the same app state, conversation
 * and voice call (which the in-call foreground service keeps alive) instead
 * of starting the app from scratch.
 */
class MainActivity : FlutterActivity() {
    private companion object {
        const val ENGINE_ID = "ameer_main_engine"
    }

    override fun provideFlutterEngine(context: Context): FlutterEngine {
        FlutterEngineCache.getInstance().get(ENGINE_ID)?.let { return it }
        val engine = FlutterEngine(context.applicationContext)
        engine.dartExecutor.executeDartEntrypoint(DartExecutor.DartEntrypoint.createDefault())
        FlutterEngineCache.getInstance().put(ENGINE_ID, engine)
        return engine
    }

    override fun shouldDestroyEngineWithHost(): Boolean = false

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // AMEER push: notification channels and tray cleanup at sign-out.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "ameer/notifications")
            .setMethodCallHandler { call, result ->
                AmeerPushChannels.handle(applicationContext, call, result)
            }
    }
}
