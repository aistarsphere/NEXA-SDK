package com.nexa.assistant

import android.Manifest
import android.app.Activity
import android.app.Application
import android.content.Context
import android.content.pm.PackageManager
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.util.Log
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.embedding.engine.plugins.activity.ActivityAware
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/** Flutter bridge for the in-call foreground service ([CallForegroundService]). */
class NexaAssistantPlugin :
    FlutterPlugin,
    MethodChannel.MethodCallHandler,
    EventChannel.StreamHandler,
    ActivityAware {

    private lateinit var context: Context
    private lateinit var methods: MethodChannel
    private lateinit var events: EventChannel
    private val main = Handler(Looper.getMainLooper())

    private var sink: EventChannel.EventSink? = null
    private var binding: ActivityPluginBinding? = null
    private val activity: Activity? get() = binding?.activity
    private var resumed = false

    /** This engine's Dart side asked for the call service and it was accepted. */
    private var startedService = false

    override fun onAttachedToEngine(b: FlutterPlugin.FlutterPluginBinding) {
        context = b.applicationContext
        // Updated installs: delete what the removed wake / assistant feature stored.
        LegacyAssistantCleanup.start(context)
        methods = MethodChannel(b.binaryMessenger, "nexa_assistant/methods")
        methods.setMethodCallHandler(this)
        events = EventChannel(b.binaryMessenger, "nexa_assistant/events")
        events.setStreamHandler(this)
        CallForegroundService.onEndRequested = { reason ->
            emit(mapOf("type" to "call", "event" to "end_requested", "reason" to reason))
        }
        CallForegroundService.onStartFailed = { reason ->
            emit(mapOf("type" to "call", "event" to "start_failed", "reason" to reason))
        }
        StarSphereIncomingCalls.listeners.add(incomingListener)
    }

    private val incomingListener: (StarSphereIncomingCalls.Event) -> Boolean = { incomingCall(it) }

    /** Delivered when Dart listens; otherwise an answer waits for `takeAnswered`. */
    private fun incomingCall(e: StarSphereIncomingCalls.Event): Boolean {
        if (sink == null) return false
        emit(e.toMap())
        return true
    }

    override fun onDetachedFromEngine(b: FlutterPlugin.FlutterPluginBinding) {
        methods.setMethodCallHandler(null)
        events.setStreamHandler(null)
        CallForegroundService.onEndRequested = null
        CallForegroundService.onStartFailed = null
        StarSphereIncomingCalls.listeners.remove(incomingListener)
        // The engine that asked for the service is gone and its call with
        // it: a service left running would hold a microphone notification
        // for a call that no longer exists. Another engine of the app (a
        // background isolate) detaching never touches the service.
        if (startedService) {
            startedService = false
            CallForegroundService.stop(b.applicationContext)
        }
    }

    // ---------------------------------------------------------------- events

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
        sink = events
    }

    override fun onCancel(arguments: Any?) {
        sink = null
    }

    private fun emit(event: Map<String, Any?>) = main.post { sink?.success(event) }

    // -------------------------------------------------------------- activity

    private val lifecycle = object : Application.ActivityLifecycleCallbacks {
        override fun onActivityResumed(a: Activity) {
            if (a === activity) resumed = true
        }

        override fun onActivityPaused(a: Activity) {
            if (a === activity) resumed = false
        }

        override fun onActivityCreated(a: Activity, s: Bundle?) {}
        override fun onActivityStarted(a: Activity) {}
        override fun onActivityStopped(a: Activity) {}
        override fun onActivitySaveInstanceState(a: Activity, s: Bundle) {}
        override fun onActivityDestroyed(a: Activity) {}
    }

    /** Applies "show over the lock screen" to this engine's activity. */
    private val overLockListener: (Boolean) -> Unit = { on ->
        main.post {
            activity?.let { CallScreenOverLock.apply(it, on) }
            emitLock()
        }
    }

    /** Lock changes (screen off or on, unlock) for the Dart side's call gate. */
    private val lockReceiver = object : android.content.BroadcastReceiver() {
        override fun onReceive(c: Context, i: android.content.Intent) {
            emitLock()
        }
    }
    private var lockReceiverOn = false

    private fun lockState(): Map<String, Any?> = mapOf(
        "type" to "device",
        "event" to "lock",
        "locked" to CallScreenOverLock.locked(context),
        "over_lock" to CallScreenOverLock.armed,
    )

    private fun emitLock() {
        emit(lockState())
    }

    override fun onAttachedToActivity(b: ActivityPluginBinding) {
        binding = b
        b.activity.application.registerActivityLifecycleCallbacks(lifecycle)
        // Only an engine with an activity (never a push library's
        // background engine) shows the call over the lock screen.
        CallScreenOverLock.listeners.add(overLockListener)
        if (CallScreenOverLock.armed) CallScreenOverLock.apply(b.activity, true)
        if (!lockReceiverOn) {
            val filter = android.content.IntentFilter().apply {
                addAction(android.content.Intent.ACTION_SCREEN_OFF)
                addAction(android.content.Intent.ACTION_SCREEN_ON)
                addAction(android.content.Intent.ACTION_USER_PRESENT)
            }
            androidx.core.content.ContextCompat.registerReceiver(
                context, lockReceiver, filter, androidx.core.content.ContextCompat.RECEIVER_NOT_EXPORTED,
            )
            lockReceiverOn = true
        }
    }

    override fun onDetachedFromActivity() {
        CallScreenOverLock.listeners.remove(overLockListener)
        if (lockReceiverOn) {
            try {
                context.unregisterReceiver(lockReceiver)
            } catch (_: IllegalArgumentException) {
            }
            lockReceiverOn = false
        }
        binding?.activity?.application?.unregisterActivityLifecycleCallbacks(lifecycle)
        binding = null
        resumed = false
    }

    override fun onReattachedToActivityForConfigChanges(b: ActivityPluginBinding) = onAttachedToActivity(b)
    override fun onDetachedFromActivityForConfigChanges() = onDetachedFromActivity()

    // --------------------------------------------------------------- methods

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "callStarted" -> callStarted(call.argument<String>("title"), call.argument<String>("endLabel"), result)
            "callEnded" -> {
                startedService = false
                CallForegroundService.stop(context)
                result.success(null)
            }
            "incomingCalls.takeAnswered" -> result.success(StarSphereIncomingCalls.takePendingAnswer())
            "callScreen.state" -> result.success(lockState())
            "incomingCalls.ringing" -> result.success(StarSphereIncomingCalls.ringing(context))
            "incomingCalls.answer" -> {
                val id = call.argument<String>("callId")
                result.success(id != null && StarSphereIncomingCalls.answer(context, id))
            }
            "incomingCalls.decline" -> {
                call.argument<String>("callId")?.let { StarSphereIncomingCalls.decline(context, it) }
                result.success(null)
            }
            "callScreen.requestUnlock" -> {
                val a = activity
                if (a != null && android.os.Build.VERSION.SDK_INT >= 26) {
                    (context.getSystemService(Context.KEYGUARD_SERVICE) as android.app.KeyguardManager)
                        .requestDismissKeyguard(a, null)
                }
                result.success(null)
            }
            "incomingCalls.voipToken" -> result.success(null) // Android uses the FCM token
            "device.locked" -> result.success(
                (context.getSystemService(Context.KEYGUARD_SERVICE) as android.app.KeyguardManager)
                    .isKeyguardLocked,
            )
            "incomingCalls.handlePush" -> {
                val data = (call.argument<Map<String, Any?>>("data") ?: emptyMap())
                    .mapValues { it.value?.toString() }
                result.success(StarSphereIncomingCalls.handlePush(context, data))
            }
            "incomingCalls.ended" -> {
                call.argument<String>("callId")?.let { StarSphereIncomingCalls.ended(context, it) }
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    /** Android 14+ only lets a microphone service start while the app is on screen. */
    private fun callStarted(title: String?, endLabel: String?, result: MethodChannel.Result) {
        if (!resumed) {
            result.success(mapOf("ok" to false, "reason" to "not_foreground"))
            return
        }
        // Android 14+ refuses a `microphone` service without RECORD_AUDIO. On
        // a first call the permission is asked after the call started: the
        // host asks again once it is granted.
        if (!micGranted()) {
            result.success(mapOf("ok" to false, "reason" to "permission_denied"))
            return
        }
        try {
            CallForegroundService.start(
                context,
                title ?: context.getString(R.string.nexa_assistant_call_title),
                endLabel ?: context.getString(R.string.nexa_assistant_call_end),
            )
            startedService = true
            result.success(mapOf("ok" to true))
        } catch (e: Exception) {
            Log.w("NexaAssistant", "call service refused: ${e.javaClass.simpleName}")
            result.success(mapOf("ok" to false, "reason" to "fgs_blocked"))
        }
    }

    private fun micGranted() =
        context.checkSelfPermission(Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED
}
