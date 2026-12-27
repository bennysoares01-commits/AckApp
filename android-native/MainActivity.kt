package com.benny.ackapp

import android.Manifest
import android.app.AlarmManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.os.IBinder
import java.io.File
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
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.net.HttpURLConnection
import java.net.URL

// Verificacao de atualizacao do bot no GitHub, sem servidor e sem
// biblioteca extra: alarme periodico + notificacao nativa.
object AtualizacaoBot {
    const val ACAO_VERIFICAR = "com.benny.ackapp.VERIFICAR_ATUALIZACAO"
    const val ACAO_DISPENSAR = "com.benny.ackapp.DISPENSAR_ATUALIZACAO"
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
        // Apertou o X: some e so volta se sair outra atualizacao nova.
        if (prefs.getString("dismissedSha", null) == sha) return
        prefs.edit().putString("lastNotifiedSha", sha).apply()
        notificar(context, sha)
    }

    fun dispensarIntent(context: Context, sha: String): PendingIntent {
        val intent = Intent(context, UpdateReceiver::class.java)
            .setAction(ACAO_DISPENSAR).putExtra("sha", sha)
        return PendingIntent.getBroadcast(
            context, 9, intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
    }

    fun dispensar(context: Context, sha: String?) {
        if (!sha.isNullOrEmpty()) {
            context.getSharedPreferences("ackapp_update", Context.MODE_PRIVATE)
                .edit().putString("dismissedSha", sha).apply()
        }
        val gerente = context.getSystemService(NotificationManager::class.java)
        gerente?.cancel(42)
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
            .setDeleteIntent(dispensarIntent(context, sha))
            .addAction(
                android.R.drawable.ic_menu_close_clear_cancel,
                "Dispensar", dispensarIntent(context, sha))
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
        if (intent?.action == AtualizacaoBot.ACAO_DISPENSAR) {
            AtualizacaoBot.dispensar(context, intent.getStringExtra("sha"))
            return
        }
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


    // Instala o DustFiles direto do AckApp: procura o APK nos
    // Downloads (baixado uma vez do GitHub Actions) e abre o
    // instalador do Android. Sem link publico do DustFiles (repo
    // na conta suspensa), nao da pra baixar direto da internet.
    private fun instalarDustFiles(): String {
        if (Build.VERSION.SDK_INT >= 26 &&
            !packageManager.canRequestPackageInstalls()) {
            try {
                startActivity(Intent(
                    Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                    Uri.parse("package:$packageName")))
            } catch (_: Exception) {}
            return "permissao"
        }
        val pastas = listOf(
            "/storage/emulated/0/Download",
            "/storage/emulated/0/Downloads")
        var apk: File? = null
        for (pasta in pastas) {
            val dir = File(pasta)
            val achados = dir.listFiles { f ->
                f.isFile && f.extension.equals("apk", true) &&
                    f.name.contains("dustfiles", true)
            }?.sortedByDescending { it.lastModified() }
            if (!achados.isNullOrEmpty()) { apk = achados.first(); break }
        }
        val arquivo = apk ?: return "nao_encontrado"
        return try {
            val uri = FileProvider.getUriForFile(
                this, "$packageName.fileprovider", arquivo)
            val intent = Intent(Intent.ACTION_VIEW).apply {
                setDataAndType(uri,
                    "application/vnd.android.package-archive")
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            startActivity(intent)
            "ok"
        } catch (_: Exception) {
            "erro"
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
                    "installDustFiles" -> {
                        result.success(instalarDustFiles())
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
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "ackapp/terminal")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "startSession" -> {
                        val id = call.argument<String>("id") ?: "Sessao"
                        val cwd = call.argument<String>("cwd")
                        val comando = call.argument<String>("command")
                        val ok = TerminalSessions.iniciar(
                            applicationContext, id, cwd, comando)
                        result.success(ok)
                    }
                    "sendInput" -> {
                        val id = call.argument<String>("id") ?: ""
                        val texto = call.argument<String>("text") ?: ""
                        result.success(TerminalSessions.enviar(id, texto))
                    }
                    "stopSession" -> {
                        val id = call.argument<String>("id") ?: ""
                        TerminalSessions.parar(applicationContext, id)
                        result.success(true)
                    }
                    "listSessions" ->
                        result.success(TerminalSessions.listar())
                    "getOutput" -> {
                        val id = call.argument<String>("id") ?: ""
                        result.success(TerminalSessions.saida(id))
                    }
                    else -> result.notImplemented()
                }
            }
    }
}


// Terminal dentro do app: varias sessoes de shell, cada uma podendo
// ligar um bot. Servico em primeiro plano com notificacao na barra
// mantem as sessoes rodando ao sair do app.
object TerminalSessions {
    class Sessao(val processo: Process) {
        val buffer = StringBuilder()
    }

    private val sessoes = linkedMapOf<String, Sessao>()
    @Volatile private var contexto: Context? = null

    @Synchronized
    fun iniciar(context: Context, id: String, cwd: String?,
                comando: String?): Boolean {
        contexto = context.applicationContext
        if (sessoes.containsKey(id)) return true
        return try {
            val construtor = ProcessBuilder("/system/bin/sh")
                .redirectErrorStream(true)
            if (!cwd.isNullOrEmpty() && File(cwd).isDirectory) {
                construtor.directory(File(cwd))
            }
            val ambiente = construtor.environment()
            ambiente["HOME"] = cwd ?: "/storage/emulated/0"
            ambiente["TERM"] = "xterm-256color"
            ambiente["PATH"] = (ambiente["PATH"] ?: "/system/bin") +
                ":/data/data/com.termux/files/usr/bin" +
                ":/data/data/com.wispmx/files/usr/bin"
            val processo = construtor.start()
            val sessao = Sessao(processo)
            sessoes[id] = sessao
            Thread {
                try {
                    processo.inputStream.bufferedReader().forEachLine { linha ->
                        synchronized(sessao.buffer) {
                            sessao.buffer.append(linha).append('\n')
                            if (sessao.buffer.length > 60000) {
                                sessao.buffer.delete(
                                    0, sessao.buffer.length - 60000)
                            }
                        }
                    }
                } catch (_: Exception) {
                }
                synchronized(this) { sessoes.remove(id) }
                atualizarServico()
            }.start()
            if (!comando.isNullOrEmpty()) enviar(id, comando + "\n")
            atualizarServico()
            true
        } catch (_: Exception) {
            false
        }
    }

    fun enviar(id: String, texto: String): Boolean {
        val sessao = synchronized(this) { sessoes[id] } ?: return false
        return try {
            synchronized(sessao.buffer) {
                sessao.buffer.append("$ ").append(texto)
            }
            sessao.processo.outputStream.write(texto.toByteArray())
            sessao.processo.outputStream.flush()
            true
        } catch (_: Exception) {
            false
        }
    }

    @Synchronized
    fun parar(context: Context, id: String) {
        contexto = context.applicationContext
        sessoes.remove(id)?.processo?.destroy()
        atualizarServico()
    }

    @Synchronized
    fun listar(): List<String> = sessoes.keys.toList()

    fun saida(id: String): String {
        val sessao = synchronized(this) { sessoes[id] } ?: return ""
        return synchronized(sessao.buffer) { sessao.buffer.toString() }
    }

    fun quantidade(): Int = synchronized(this) { sessoes.size }

    private fun atualizarServico() {
        val ctx = contexto ?: return
        try {
            if (quantidade() > 0) {
                val intent = Intent(ctx, TerminalService::class.java)
                if (Build.VERSION.SDK_INT >= 26) {
                    ctx.startForegroundService(intent)
                } else {
                    ctx.startService(intent)
                }
            } else {
                ctx.stopService(Intent(ctx, TerminalService::class.java))
            }
        } catch (_: Exception) {
        }
    }
}

class TerminalService : Service() {
    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(
        intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == "PARAR_TUDO") {
            for (id in TerminalSessions.listar()) {
                TerminalSessions.parar(applicationContext, id)
            }
            stopForeground(STOP_FOREGROUND_REMOVE)
            stopSelf()
            return START_NOT_STICKY
        }
        val canal = "ackapp_terminal"
        if (Build.VERSION.SDK_INT >= 26) {
            val gerente = getSystemService(NotificationManager::class.java)
            gerente?.createNotificationChannel(NotificationChannel(
                canal, "AckApp terminal",
                NotificationManager.IMPORTANCE_LOW))
        }
        val abrir = packageManager.getLaunchIntentForPackage(packageName)
        val pendente = if (abrir != null) PendingIntent.getActivity(
            this, 20, abrir,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        else null
        val parar = PendingIntent.getService(
            this, 21,
            Intent(this, TerminalService::class.java).setAction("PARAR_TUDO"),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        val n = TerminalSessions.quantidade()
        val construtor = if (Build.VERSION.SDK_INT >= 26)
            Notification.Builder(this, canal)
        else
            @Suppress("DEPRECATION") Notification.Builder(this)
        val notificacao = construtor
            .setSmallIcon(android.R.drawable.stat_sys_download_done)
            .setContentTitle("AckApp - bot ligado")
            .setContentText(
                if (n == 1) "1 sessao rodando no terminal"
                else "$n sessoes rodando no terminal")
            .setOngoing(true)
            .setContentIntent(pendente)
            .addAction(
                android.R.drawable.ic_menu_close_clear_cancel,
                "Parar tudo", parar)
            .build()
        startForeground(43, notificacao)
        return START_STICKY
    }
}
