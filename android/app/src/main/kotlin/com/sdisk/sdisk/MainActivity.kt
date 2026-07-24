package com.sdisk.sdisk

import android.content.Context
import android.net.wifi.WifiManager
import android.os.Build
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    // 持有 MulticastLock 以接收局域网 UDP 广播发现报文（DESIGN §3.4）。
    private var multicastLock: WifiManager.MulticastLock? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.sdisk.sdisk/device")
            .setMethodCallHandler { call, result ->
                if (call.method == "getDisplayName") {
                    val fromSettings = Settings.Global.getString(
                        contentResolver,
                        Settings.Global.DEVICE_NAME,
                    )?.trim()
                    val name = if (!fromSettings.isNullOrEmpty()) {
                        fromSettings
                    } else {
                        "${Build.MANUFACTURER} ${Build.MODEL}".trim()
                    }
                    result.success(name)
                } else {
                    result.notImplemented()
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.sdisk.sdisk/debug")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "getAutoShareIntent" -> result.success(
                        intent?.getBooleanExtra("sdisk_auto_share", false) ?: false,
                    )
                    "getAutoAddLanHost" -> result.success(
                        intent?.getStringExtra("sdisk_auto_add_lan_host"),
                    )
                    "getAutoCopyFromLan" -> result.success(
                        intent?.getStringExtra("sdisk_auto_copy_from_lan"),
                    )
                    else -> result.notImplemented()
                }
            }
    }

    override fun onNewIntent(intent: android.content.Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
    }

    override fun onStart() {
        super.onStart()
        if (multicastLock == null) {
            val wifi = applicationContext.getSystemService(Context.WIFI_SERVICE) as WifiManager
            multicastLock = wifi.createMulticastLock("sdisk-discovery").apply {
                setReferenceCounted(true)
                acquire()
            }
        }
    }

    override fun onStop() {
        multicastLock?.let { if (it.isHeld) it.release() }
        multicastLock = null
        super.onStop()
    }
}
