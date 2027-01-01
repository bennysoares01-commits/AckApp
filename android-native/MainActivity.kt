package com.ackapp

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
import android.system.Os
import java.io.FileOutputStream
import java.net.HttpURLConnection
import java.net.URL
import java.util.zip.ZipInputStream

// Verificacao de atualizacao do bot no GitHub, sem servidor e sem
// biblioteca extra: alarme periodico + notificacao nativa.
object AtualizacaoBot {
    const val ACAO_VERIFICAR = "com.ackapp.VERIFICAR_ATUALIZACAO"
    const val ACAO_DISPENSAR = "com.ackapp.DISPENSAR_ATUALIZACAO"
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


// Ambiente embutido do AckApp (igual WispMux): o bootstrap oficial
// (bash, apt, pkg...) vai dentro do APK como asset e e extraido na
// primeira abertura do terminal pra files/usr. Os binarios tem o
// caminho /data/data/com.ackapp gravado (mesmo tamanho do caminho
// original, trocado na compilacao), por isso o applicationId do app
// e com.ackapp. Pra executar binario da pasta do app, o targetSdk
// fica em 28 (mesma rota do WispMux); sem isso o Android bloqueia.
object AmbienteAck {
    fun prefixo(context: Context): File =
        File(context.filesDir, "usr")

    fun casa(context: Context): File =
        File(context.filesDir, "home")

    fun pronto(context: Context): Boolean =
        File(prefixo(context), "bin/bash").exists()

    // Extrai o bootstrap se ainda nao extraiu. Roda em segundo plano;
    // o log vai pra sessao do terminal pra pessoa ver o progresso.
    // Devolve true se o ambiente esta pronto pra usar.
    @Synchronized
    fun garantir(context: Context, log: (String) -> Unit): Boolean {
        val prefixo = prefixo(context)
        val casa = casa(context)
        casa.mkdirs()
        File(prefixo, "tmp").mkdirs()
        if (!pronto(context)) {
            log("Preparando o ambiente do AckApp (so na primeira vez)...")
            val staging = File(context.filesDir, "usr-staging")
            try {
                apagar(staging)
                staging.mkdirs()
                extrair(context, staging, log)
                if (prefixo.exists()) apagar(prefixo)
                if (!staging.renameTo(prefixo)) {
                    log("Nao deu pra preparar o ambiente. " +
                        "Libere espaco no celular e tente de novo.")
                    return false
                }
                log("Ambiente pronto.")
            } catch (e: Exception) {
                log("Nao deu pra preparar o ambiente: ${e.message}")
                apagar(staging)
                return false
            }
        }
        atualizarScripts(context)
        garantirLinksStorage(casa)
        return pronto(context)
    }

    private fun extrair(context: Context, destino: File,
                        log: (String) -> Unit) {
        var links: List<String> = emptyList()
        context.assets.open("bootstrap-aarch64.zip").use { entrada ->
            ZipInputStream(entrada).use { zip ->
                var item = zip.nextEntry
                var total = 0
                while (item != null) {
                    val nome = item.name
                    if (nome == "SYMLINKS.txt") {
                        links = zip.readBytes().toString(Charsets.UTF_8)
                            .lines().filter { it.isNotBlank() }
                    } else if (item.isDirectory) {
                        File(destino, nome).mkdirs()
                    } else {
                        val arquivo = File(destino, nome)
                        arquivo.parentFile?.mkdirs()
                        FileOutputStream(arquivo).use { saida ->
                            zip.copyTo(saida)
                        }
                        // Tudo executavel pro dono: bin, libexec,
                        // metodos do apt e bibliotecas precisam.
                        arquivo.setExecutable(true, true)
                        arquivo.setReadable(true, true)
                        arquivo.setWritable(true, true)
                        total++
                        if (total % 800 == 0) {
                            log("Extraindo o ambiente... $total arquivos")
                        }
                    }
                    zip.closeEntry()
                    item = zip.nextEntry
                }
            }
        }
        // Links simbolicos do bootstrap: "alvo←caminho-do-link".
        for (linha in links) {
            val partes = linha.split("←")
            if (partes.size != 2) continue
            val alvo = partes[0]
            val link = File(destino, partes[1])
            try {
                link.parentFile?.mkdirs()
                if (link.exists() || ehLink(link)) link.delete()
                Os.symlink(alvo, link.absolutePath)
            } catch (_: Exception) {
            }
        }
    }

    private fun ehLink(arquivo: File): Boolean = try {
        Os.lstat(arquivo.absolutePath)
        arquivo.canonicalPath != arquivo.absolutePath
    } catch (_: Exception) {
        false
    }

    // Scripts do AckApp atualizados pelo APK: atualizar o app por
    // cima corrige pkg/ack-setup sem apagar o ambiente instalado.
    private fun atualizarScripts(context: Context) {
        val bin = File(prefixo(context), "bin")
        if (!bin.isDirectory) return
        for (nome in listOf("ack-setup", "ack-pkg", "pkg",
                            "ackapp-setup-storage")) {
            try {
                val destino = File(bin, nome)
                val tmp = File(bin, "$nome.tmp")
                context.assets.open("ackapp/$nome").use { entrada ->
                    FileOutputStream(tmp).use { saida ->
                        entrada.copyTo(saida)
                    }
                }
                tmp.setExecutable(true, false)
                if (!tmp.renameTo(destino)) tmp.delete()
            } catch (_: Exception) {
                // Nunca impedir o terminal de abrir por causa disto.
            }
        }
    }

    private fun garantirLinksStorage(casa: File) {
        try {
            val storage = File(casa, "storage")
            storage.mkdirs()
            val raiz = "/storage/emulated/0"
            val pares = listOf(
                "shared" to raiz,
                "downloads" to "$raiz/Download",
                "dcim" to "$raiz/DCIM",
                "pictures" to "$raiz/Pictures",
                "music" to "$raiz/Music",
                "movies" to "$raiz/Movies",
                "documents" to "$raiz/Documents")
            for ((nome, alvo) in pares) {
                val link = File(storage, nome)
                if (!link.exists() && !ehLink(link)) {
                    try {
                        Os.symlink(alvo, link.absolutePath)
                    } catch (_: Exception) {
                    }
                }
            }
        } catch (_: Exception) {
        }
    }

    private fun apagar(arquivo: File) {
        if (!arquivo.exists() && !ehLink(arquivo)) return
        if (arquivo.isDirectory && !ehLink(arquivo)) {
            arquivo.listFiles()?.forEach { apagar(it) }
        }
        arquivo.delete()
    }
}

// Terminal dentro do app: varias sessoes no ambiente embutido, cada
// uma podendo ligar o bot. Servico em primeiro plano com notificacao
// na barra mantem as sessoes rodando ao sair do app.
object TerminalSessions {
    class Sessao {
        @Volatile var processo: Process? = null
        @Volatile var cancelada = false
        val buffer = StringBuilder()

        fun registrar(texto: String) {
            synchronized(buffer) {
                buffer.append(texto)
                if (buffer.length > 60000) {
                    buffer.delete(0, buffer.length - 60000)
                }
            }
        }
    }

    private val sessoes = linkedMapOf<String, Sessao>()
    @Volatile private var contexto: Context? = null

    @Synchronized
    fun iniciar(context: Context, id: String, cwd: String?,
                comando: String?): Boolean {
        contexto = context.applicationContext
        if (sessoes.containsKey(id)) return true
        val sessao = Sessao()
        sessoes[id] = sessao
        atualizarServico()
        Thread {
            val ctx = context.applicationContext
            val ok = AmbienteAck.garantir(ctx) { linha ->
                sessao.registrar(linha + "\n")
            }
            if (!ok || sessao.cancelada) {
                if (!sessao.cancelada) {
                    sessao.registrar(
                        "Ambiente nao ficou pronto. Feche a sessao " +
                            "e tente de novo.\n")
                }
                synchronized(this) { sessoes.remove(id) }
                atualizarServico()
                return@Thread
            }
            try {
                val prefixo = AmbienteAck.prefixo(ctx)
                val casa = AmbienteAck.casa(ctx)
                val bash = File(prefixo, "bin/bash").absolutePath
                val construtor = ProcessBuilder(bash, "-l")
                    .redirectErrorStream(true)
                val pasta = if (!cwd.isNullOrEmpty() &&
                    File(cwd).isDirectory) File(cwd) else casa
                construtor.directory(pasta)
                val ambiente = construtor.environment()
                ambiente["PREFIX"] = prefixo.absolutePath
                ambiente["HOME"] = casa.absolutePath
                ambiente["SHELL"] = bash
                ambiente["PATH"] = prefixo.absolutePath + "/bin:" +
                    (ambiente["PATH"] ?: "/system/bin")
                ambiente["TMPDIR"] = File(prefixo, "tmp").absolutePath
                ambiente["TERM"] = "xterm-256color"
                ambiente["LANG"] = "en_US.UTF-8"
                ambiente["ANDROID_ROOT"] = "/system"
                ambiente["ANDROID_DATA"] = "/data"
                ambiente["EXTERNAL_STORAGE"] = "/storage/emulated/0"
                val exec = File(prefixo, "lib/libtermux-exec.so")
                if (exec.exists()) {
                    ambiente["LD_PRELOAD"] = exec.absolutePath
                }
                val processo = construtor.start()
                sessao.processo = processo
                if (sessao.cancelada) {
                    processo.destroy()
                }
                Thread {
                    try {
                        processo.inputStream.bufferedReader()
                            .forEachLine { linha ->
                                sessao.registrar(linha + "\n")
                            }
                    } catch (_: Exception) {
                    }
                    synchronized(this) { sessoes.remove(id) }
                    atualizarServico()
                }.start()
                if (!comando.isNullOrEmpty()) enviar(id, comando + "\n")
            } catch (e: Exception) {
                sessao.registrar(
                    "Nao deu pra abrir o terminal: ${e.message}\n")
                synchronized(this) { sessoes.remove(id) }
                atualizarServico()
            }
        }.start()
        return true
    }

    fun enviar(id: String, texto: String): Boolean {
        val sessao = synchronized(this) { sessoes[id] } ?: return false
        val processo = sessao.processo ?: return false
        return try {
            sessao.registrar("$ " + texto)
            processo.outputStream.write(texto.toByteArray())
            processo.outputStream.flush()
            true
        } catch (_: Exception) {
            false
        }
    }

    @Synchronized
    fun parar(context: Context, id: String) {
        contexto = context.applicationContext
        val sessao = sessoes.remove(id)
        sessao?.cancelada = true
        // destroyForcibly garante que o node do bot morre junto no
        // reiniciar, sem ficar processo orfao segurando a sessao.
        try {
            if (Build.VERSION.SDK_INT >= 26) {
                sessao?.processo?.destroyForcibly()
            } else {
                sessao?.processo?.destroy()
            }
        } catch (_: Exception) {
            try { sessao?.processo?.destroy() } catch (_: Exception) {}
        }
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
