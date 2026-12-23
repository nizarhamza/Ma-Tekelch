package com.yakel.yakel

import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageInstaller
import android.media.AudioAttributes
import android.media.AudioManager
import android.net.ConnectivityManager
import android.os.Build
import android.os.Bundle
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import kotlin.concurrent.thread

class MainActivity : FlutterActivity() {
    private var updates: MethodChannel? = null
    private var sound: MethodChannel? = null
    private val audio by lazy { getSystemService(AudioManager::class.java) }

    /** On silent or vibrate. */
    private val quiet get() = audio.ringerMode != AudioManager.RINGER_MODE_NORMAL

    /** Music or a video of another app. The sounds of this app count as a game. */
    private fun othersPlaying() = Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
        audio.activePlaybackConfigurations.any {
            it.audioAttributes.usage == AudioAttributes.USAGE_MEDIA
        }

    private val ringer = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) {
            sound?.invokeMethod("quiet", quiet)
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // A host whose screen sleeps would freeze the game for everyone.
        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        registerReceiver(ringer, IntentFilter(AudioManager.RINGER_MODE_CHANGED_ACTION))
    }

    override fun onDestroy() {
        unregisterReceiver(ringer)
        super.onDestroy()
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        sound = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "matekelch/sound")
        sound?.setMethodCallHandler { call, result ->
            when (call.method) {
                "quiet" -> result.success(quiet)
                "othersPlaying" -> result.success(othersPlaying())
                else -> result.notImplemented()
            }
        }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "matekelch/device")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "key" -> runCatching { deviceKey(call.arguments as String) }
                        .onSuccess { result.success(it) }
                        .onFailure { result.error("key", it.message, null) }
                    else -> result.notImplemented()
                }
            }
        updates = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "matekelch/update")
        updates?.setMethodCallHandler { call, result ->
            when (call.method) {
                "info" -> result.success(info())
                "install" -> {
                    val file = File(call.arguments as String)
                    // Copying the file would freeze the screen for a moment.
                    thread {
                        val error = runCatching { install(file) }.exceptionOrNull()
                        runOnUiThread {
                            if (error == null) result.success(null)
                            else result.error("install", error.message, null)
                        }
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    /** The key of this phone, [new] when it has none. Android backs up nothing in this folder. */
    private fun deviceKey(new: String): String {
        val file = File(noBackupFilesDir, "device_key")
        if (file.exists()) file.readText().takeIf { it.isNotEmpty() }?.let { return it }
        // Complete or not at all, even when the phone turns off here.
        val fresh = File(noBackupFilesDir, "device_key.new")
        fresh.writeText(new)
        check(fresh.renameTo(file))
        return new
    }

    @Suppress("DEPRECATION")
    private fun info(): Map<String, Any> {
        val app = packageManager.getPackageInfo(packageName, 0)
        // Files of earlier updates are of no use any more.
        val folder = File(cacheDir, "updates").apply { mkdirs() }
        folder.listFiles()?.filter { it.name == "update-${app.versionName}.apk" }?.forEach { it.delete() }
        return mapOf(
            "version" to (app.versionName ?: "0"),
            "code" to app.versionCode,
            "folder" to folder.path,
            // Mobile data, or a Wi-Fi shared from a phone.
            "metered" to getSystemService(ConnectivityManager::class.java).isActiveNetworkMetered,
        )
    }

    private fun install(file: File) {
        val installer = packageManager.packageInstaller
        val params = PackageInstaller.SessionParams(PackageInstaller.SessionParams.MODE_FULL_INSTALL)
        params.setAppPackageName(packageName)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            // Android still asks unless this app installed itself before.
            params.setRequireUserAction(PackageInstaller.SessionParams.USER_ACTION_NOT_REQUIRED)
        }
        installer.openSession(installer.createSession(params)).use { session ->
            session.openWrite("app", 0, file.length()).use { out ->
                file.inputStream().use { it.copyTo(out) }
                session.fsync(out)
            }
            val answer = Intent(this, MainActivity::class.java).setAction(INSTALL)
            var flags = PendingIntent.FLAG_UPDATE_CURRENT
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) flags = flags or PendingIntent.FLAG_MUTABLE
            session.commit(PendingIntent.getActivity(this, 0, answer, flags).intentSender)
        }
    }

    @Suppress("DEPRECATION")
    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        if (intent.action != INSTALL) return
        when (intent.getIntExtra(PackageInstaller.EXTRA_STATUS, PackageInstaller.STATUS_FAILURE)) {
            PackageInstaller.STATUS_PENDING_USER_ACTION ->
                intent.getParcelableExtra<Intent>(Intent.EXTRA_INTENT)?.let { startActivity(it) }
            PackageInstaller.STATUS_SUCCESS -> Unit
            // True: the player said no, which is not an error.
            PackageInstaller.STATUS_FAILURE_ABORTED -> updates?.invokeMethod("failed", true)
            else -> updates?.invokeMethod("failed", false)
        }
    }

    private companion object {
        const val INSTALL = "com.yakel.yakel.INSTALL"
    }
}
