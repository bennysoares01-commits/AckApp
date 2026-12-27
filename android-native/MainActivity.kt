package com.benny.ackapp

import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "ackapp/files")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    // O AckApp le e edita a pasta do bot no armazenamento
                    // do celular; sem o acesso a todos os arquivos o
                    // Android esconde a pasta e o bot parece nao existir.
                    "hasAllFilesAccess" -> {
                        val ok = if (Build.VERSION.SDK_INT >= 30)
                            Environment.isExternalStorageManager() else true
                        result.success(ok)
                    }
                    "requestAllFilesAccess" -> {
                        try {
                            if (Build.VERSION.SDK_INT >= 30 &&
                                !Environment.isExternalStorageManager()) {
                                val intent = Intent(
                                    Settings.ACTION_MANAGE_APP_ALL_FILES_ACCESS_PERMISSION,
                                    Uri.parse("package:$packageName"))
                                startActivity(intent)
                            }
                            result.success(true)
                        } catch (e: Exception) {
                            try {
                                startActivity(Intent(
                                    Settings.ACTION_MANAGE_ALL_FILES_ACCESS_PERMISSION))
                                result.success(true)
                            } catch (e2: Exception) {
                                result.success(false)
                            }
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }
}
