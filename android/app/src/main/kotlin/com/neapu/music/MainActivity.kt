package com.neapu.music

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.provider.Settings
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : AudioServiceActivity() {
    companion object {
        private const val CHANNEL = "com.neapu.music/platform_permissions"
        private const val PERMISSION_ACCESS_LOCAL_NETWORK = "android.permission.ACCESS_LOCAL_NETWORK"
        private const val REQ_LOCAL_NETWORK = 1001
        private const val REQ_NOTIFICATIONS = 1002
    }

    private var pendingLocalNetworkResult: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "isLocalNetworkPermissionRequired" -> {
                        result.success(isLocalNetworkRequired())
                    }
                    "isLocalNetworkPermissionGranted" -> {
                        result.success(isLocalNetworkGranted())
                    }
                    "requestLocalNetworkPermission" -> {
                        if (!isLocalNetworkRequired() || isLocalNetworkGranted()) {
                            result.success(true)
                        } else {
                            pendingLocalNetworkResult?.success(false)
                            pendingLocalNetworkResult = result
                            ActivityCompat.requestPermissions(
                                this,
                                arrayOf(PERMISSION_ACCESS_LOCAL_NETWORK),
                                REQ_LOCAL_NETWORK,
                            )
                        }
                    }
                    "ensureNotificationPermission" -> {
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                            val granted = ContextCompat.checkSelfPermission(
                                this,
                                Manifest.permission.POST_NOTIFICATIONS,
                            ) == PackageManager.PERMISSION_GRANTED
                            if (!granted) {
                                ActivityCompat.requestPermissions(
                                    this,
                                    arrayOf(Manifest.permission.POST_NOTIFICATIONS),
                                    REQ_NOTIFICATIONS,
                                )
                            }
                            result.success(granted)
                        } else {
                            result.success(true)
                        }
                    }
                    "openAppSettings" -> {
                        val intent = Intent(
                            Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                            Uri.fromParts("package", packageName, null),
                        ).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        startActivity(intent)
                        result.success(true)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == REQ_LOCAL_NETWORK) {
            val granted = (grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED) ||
                isLocalNetworkGranted()
            pendingLocalNetworkResult?.success(granted)
            pendingLocalNetworkResult = null
        }
    }

    private fun isLocalNetworkRequired(): Boolean = Build.VERSION.SDK_INT >= 37

    private fun isLocalNetworkGranted(): Boolean {
        if (!isLocalNetworkRequired()) return true
        return ContextCompat.checkSelfPermission(
            this,
            PERMISSION_ACCESS_LOCAL_NETWORK,
        ) == PackageManager.PERMISSION_GRANTED
    }
}
