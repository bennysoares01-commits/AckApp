package com.benny.ackapp

import android.Manifest
import android.app.AlarmManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Environment
import android.os.SystemClock
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.net.HttpURLConnection
import java.net.URL

// Verificacao de atualizacao do bot no GitHub, sem servidor e sem
// biblioteca extra: alarme periodico + notificacao nativa.
object AtualizacaoBot {
    const val ACAO_VERIFICAR = "com.benny.ackapp.VERIFICAR_ATUALIZACAO"
    private const val API =
        "https://api.github.com/repos/bennysoares01-commits/AckermanBot-md-/commits/main"
    private const val CANAL = "ackapp_atualizacoes"
    private const val INTERVALO_MS = 6L * 60L * 60L * 1000L // 6 horas

    fun criarCanal(context: Context) {
        if (Build.VERSION.SDK_INT >= 26) {
            val canal = NotificationChannel(
                CANAL, "Atualizacoes do AckermanBot",
                NotificationManager.IMPORTANCE_DEFAULT)
            canal.description =
                "Avisa quando sai uma atualizacao nova do bot no GitHub"
            val gerente = context.getSystemService(NotificationManager::class.java)
            gerente?.createNotificationChannel(canal)
        }
    }

    fun agendar(context: Context) {
        try {
            val alarme = context.getSystemService(Context.ALARM_SERVICE)
                as AlarmManager
            val intent = Intent(context, UpdateReceiver::class.java)
                .setAction(ACAO_VERIFICAR)
            val pendente = PendingIntent.getBroadcast(
                context, 7, intent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
            alarme.setInexactRepeating(
                AlarmManager.ELAPSED_REALTIME_WAKEUP,
                SystemClock.elapsedRealtime() + INTERVALO_MS,
                INTERVALO_MS, pendente)
        } catch (_: Exception) {
        }
    }

    // Busca o commit mais novo no GitHub e notifica se for diferente do
    // commit instalado no celular (guardado pelo app) e ainda nao avisado.
    fun verificar(context: Context) {
        val prefs = context.getSharedPreferences("ackapp_update", Context.MODE_PRIVATE)
        val local = prefs.getString("localSha", null) ?: return
        var remoto: String? = null
        try {
            val conexao = URL(API).openConnection() as HttpURLConnection
            conexao.connectTimeout = 15000
            conexao.readTimeout = 15000
            conexao.setRequestProperty("User-Agent", "AckApp")
            conexao.setRequestProperty("Accept", "application/vnd.github+json")
            if (conexao.responseCode == 200) {
                val corpo = conexao.inputStream.bufferedReader().readText()
                remoto = Regex("\"sha\"\\s*:\\s*\"([0-9a-f]{40})\"")
                    .find(corpo)?.groupValues?.get(1)
            }
            conexao.disconnect()
        } catch (_: Exception) {
            return
        }
        val sha = remoto ?: return
        if (sha == local) {
            prefs.edit().remove("lastNotifiedSha").apply()
            return
        }
        if (prefs.getString("lastNotifiedSha", null) == sha) return
        prefs.edit().putString("lastNotifiedSha", sha).apply()
        notificar(context, sha)
    }

    fun notificar(context: Context, sha: String) {
        criarCanal(context)
        val abrir = context.packageManager
            .getLaunchIntentForPackage(context.packageName)
        val pendente = if (abrir != null) PendingIntent.getActivity(
            context, 8, abrir,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        else null
        val construtor = if (Build.VERSION.SDK_INT >= 26)
            Notification.Builder(context, CANAL)
        else
            @Suppress("DEPRECATION") Notification.Builder(context)
        val notificacao = construtor
            .setSmallIcon(android.R.drawable.stat_sys_download_done)
            .setContentTitle("Atualizacao nova do AckermanBot")
            .setContentText(
                "Saiu uma versao nova no GitHub (${sha.take(7)}). " +
                    "Abra o AckApp ou mande o comando de atualizacao no WhatsApp.")
            .setStyle(Notification.BigTextStyle().bigText(
                "Saiu uma versao nova do AckermanBot no GitHub " +
                    "(${sha.take(7)}). Abra o AckApp, aba Atualizar, ou " +
                    "mande o comando de atualizacao no WhatsApp do bot."))
            .setAutoCancel(true)
            .setContentIntent(pendente)
            .build()
        val gerente = context.getSystemService(NotificationManager::class.java)
        try {
            gerente?.notify(42, notificacao)
        } catch (_: SecurityException) {
            // Sem permissao de notificacao: o aviso dentro do app continua.
        }
    }
}

class UpdateReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent?) {
        if (intent?.action == Intent.ACTION_BOOT_COMPLETED) {
            AtualizacaoBot.agendar(context)
            return
        }
        val pendente = goAsync()
        Thread {
            try {
                AtualizacaoBot.verificar(context.applicationContext)
            } finally {
                pendente.finish()
            }
        }.start()
    }
}

class MainActivity : FlutterActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        AtualizacaoBot.criarCanal(this)
        AtualizacaoBot.agendar(this)
        pedirPermissaoNotificacao()
    }

    private fun pedirPermissaoNotificacao() {
        if (Build.VERSION.SDK_INT >= 33 &&
            checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) !=
            PackageManager.PERMISSION_GRANTED) {
            requestPermissions(
                arrayOf(Manifest.permission.POST_NOTIFICATIONS), 11)
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "ackapp/files")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    // O AckApp le e edita a pasta do bot no armazenamento
                    // do celular; sem o acesso a todos os arquivos o
                    // Android deixa ate enxergar a pasta, mas nega salvar
                    // (Permission denied). Por isso o app confere a
                    // permissao antes de ler e antes de salvar.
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
                    "requestNotificationPermission" -> {
                        pedirPermissaoNotificacao()
                        result.success(true)
                    }
                    // Guarda o commit instalado pra verificacao periodica
                    // saber se o do GitHub e novo.
                    "saveUpdateState" -> {
                        val local = call.argument<String>("localSha")
                        val prefs = getSharedPreferences(
                            "ackapp_update", Context.MODE_PRIVATE)
                        val editor = prefs.edit()
                        if (local.isNullOrEmpty()) editor.remove("localSha")
                        else editor.putString("localSha", local)
                        editor.apply()
                        AtualizacaoBot.agendar(this)
                        result.success(true)
                    }
                    // Verificacao imediata (ao abrir o app), em segundo plano.
                    "checkUpdateNow" -> {
                        Thread {
                            AtualizacaoBot.verificar(applicationContext)
                        }.start()
                        result.success(true)
                    }
                    else -> result.notImplemented()
                }
            }
    }
}
