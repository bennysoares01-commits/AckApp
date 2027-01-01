import 'dart:convert';
import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:url_launcher/url_launcher.dart';

// AckApp - painel do AckermanBot, by Benny.
// Sem servidor: tudo e lido e editado na pasta do bot no proprio celular.

const String kRepoUrl =
    'https://github.com/bennysoares01-commits/AckermanBot-md-';
const String kRepoApi =
    'https://api.github.com/repos/bennysoares01-commits/AckermanBot-md-/commits/main';
const String kCriadorWhats = 'https://wa.me/559181626178';
const String kCanalUrl =
    'https://whatsapp.com/channel/0029Vb9Mrr99hXF072USm71Y';

const Color kAzul = Color(0xFF2E7CF6);
const Color kRoxo = Color(0xFF8B5CF6);
const Color kFundo = Color(0xFF0B1020);
const Color kCartao = Color(0xFF151B33);
const Color kTextoFraco = Color(0xFF9AA7C7);

const MethodChannel _files = MethodChannel('ackapp/files');

// Acesso a todos os arquivos: sem ele o Android ate deixa enxergar a
// pasta do bot, mas nega salvar (Permission denied). Conferir sempre
// antes de ler e antes de salvar.
Future<bool> temAcessoArquivos() async {
  try {
    return await _files.invokeMethod<bool>('hasAllFilesAccess') ?? false;
  } catch (_) {
    return false;
  }
}

Future<void> pedirAcessoArquivos() async {
  try {
    await _files.invokeMethod('requestAllFilesAccess');
  } catch (_) {}
}

String? commitLocalBot(String pasta) {
  try {
    final ref = File('$pasta/.git/refs/heads/main');
    if (ref.existsSync()) return ref.readAsStringSync().trim();
    final head = File('$pasta/.git/HEAD');
    if (head.existsSync()) {
      final texto = head.readAsStringSync().trim();
      if (texto.length >= 40) return texto.substring(0, 40);
    }
    final packed = File('$pasta/.git/packed-refs');
    if (packed.existsSync()) {
      for (final linha in packed.readAsLinesSync()) {
        if (linha.endsWith('refs/heads/main')) {
          return linha.split(' ').first.trim();
        }
      }
    }
  } catch (_) {}
  return null;
}

void main() => runApp(const AckApp());

class AckApp extends StatelessWidget {
  const AckApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'AckApp',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: Brightness.dark,
        scaffoldBackgroundColor: kFundo,
        colorScheme: const ColorScheme.dark(
          primary: kAzul,
          secondary: kRoxo,
          surface: kCartao,
        ),
        useMaterial3: true,
      ),
      home: const TelaPrincipal(),
    );
  }
}

// ---------- Leitura da pasta do bot ----------

class BotInfo {
  final Directory pasta;
  final Map<String, String> config;
  final bool sessaoRegistrada;
  final DateTime? ultimaAtividade;
  final String versao;
  final Map<String, List<String>> comandos;
  final File? fotoMenu;

  BotInfo({
    required this.pasta,
    required this.config,
    required this.sessaoRegistrada,
    required this.ultimaAtividade,
    required this.versao,
    required this.comandos,
    required this.fotoMenu,
  });

  String get nomeBot => config['nomeBot'] ?? 'AckermanBot';
  String get prefixo => config['prefixo'] ?? '+';
}

const List<String> _pastasCandidatas = [
  '/storage/emulated/0/AckermanBot-md-',
  '/storage/emulated/0/AckermanBot-md',
  '/storage/emulated/0/AkiraBot-md-',
  '/storage/emulated/0/Download/AckermanBot-md-',
  '/storage/emulated/0/Download/AckermanBot-md',
  '/storage/emulated/0/Downloads/AckermanBot-md-',
  '/storage/emulated/0/Downloads/AckermanBot-md',
];

// A pessoa pode renomear a pasta pro nome que escolheu pro bot
// (ex.: KorosBot-md-). Isso nao atrapalha a atualizacao: o git mora
// dentro da pasta, nao no nome dela, e o config.js com o nome
// escolhido e preservado no pull. Pra o app achar o bot mesmo com a
// pasta renomeada, alem dos nomes conhecidos ele varre o topo do
// armazenamento e dos Downloads procurando a assinatura do bot.
List<String> _candidatas() {
  final lista = <String>[..._pastasCandidatas];
  for (final base in [
    '/storage/emulated/0',
    '/storage/emulated/0/Download',
    '/storage/emulated/0/Downloads',
  ]) {
    try {
      final itens = Directory(base).listSync()
        ..sort((a, b) => a.path.compareTo(b.path));
      for (final item in itens) {
        if (item is! Directory) continue;
        final caminho = item.path;
        if (lista.contains(caminho)) continue;
        final ehBot = File('$caminho/config.js').existsSync() &&
            File('$caminho/index.js').existsSync() &&
            (File('$caminho/core/pacote.bin').existsSync() ||
                File('$caminho/handler.js').existsSync());
        if (ehBot) lista.add(caminho);
      }
    } catch (_) {}
  }
  return lista;
}

Map<String, String> _lerConfig(File arquivo) {
  final valores = <String, String>{};
  try {
    final texto = arquivo.readAsStringSync();
    for (final campo in [
      'nomeBot',
      'nomeDono',
      'numeroDono',
      'numeroBot',
      'prefixo',
    ]) {
      final m = RegExp(
              campo + r"""\s*:\s*['"]([^'"]*)['"]""")
          .firstMatch(texto);
      if (m != null) valores[campo] = m.group(1) ?? '';
    }
  } catch (_) {}
  return valores;
}

BotInfo? detectarBot() {
  for (final caminho in _candidatas()) {
    final pasta = Directory(caminho);
    final configFile = File('$caminho/config.js');
    final indexFile = File('$caminho/index.js');
    try {
      if (!pasta.existsSync() ||
          !configFile.existsSync() ||
          !indexFile.existsSync()) {
        continue;
      }
    } catch (_) {
      continue;
    }

    // Sessao: QrCode/creds.json com registered true = numero conectado.
    var registrada = false;
    DateTime? atividade;
    for (final nome in ['QrCode', 'qrCod', 'session_auth']) {
      final creds = File('$caminho/$nome/creds.json');
      try {
        if (creds.existsSync()) {
          atividade = creds.lastModifiedSync();
          final dados = jsonDecode(creds.readAsStringSync());
          if (dados is Map && dados['registered'] == true) {
            registrada = true;
          }
          break;
        }
      } catch (_) {}
    }

    var versao = '';
    try {
      final pkg = jsonDecode(
          File('$caminho/package.json').readAsStringSync());
      if (pkg is Map) versao = '${pkg['version'] ?? ''}';
    } catch (_) {}

    // Comandos reais da pasta, agrupados pela subpasta de comandos/.
    // Na distribuicao os comandos ficam no pacote, entao pode vir vazio;
    // nesse caso a tela usa o catalogo padrao.
    final comandos = <String, List<String>>{};
    try {
      final raiz = Directory('$caminho/comandos');
      if (raiz.existsSync()) {
        for (final item in raiz.listSync(recursive: true)) {
          if (item is File && item.path.endsWith('.js')) {
            final relativo =
                item.path.substring(raiz.path.length + 1);
            final partes = relativo.split('/');
            final grupo = partes.length > 1 ? partes.first : 'geral';
            final nome = partes.last.replaceAll('.js', '');
            comandos.putIfAbsent(grupo, () => []).add(nome);
          }
        }
        for (final lista in comandos.values) {
          lista.sort();
        }
      }
    } catch (_) {}

    File? foto;
    for (final nome in ['media/menu.jpg', 'media/menu.png']) {
      final f = File('$caminho/$nome');
      try {
        if (f.existsSync()) {
          foto = f;
          break;
        }
      } catch (_) {}
    }

    return BotInfo(
      pasta: pasta,
      config: _lerConfig(configFile),
      sessaoRegistrada: registrada,
      ultimaAtividade: atividade,
      versao: versao,
      comandos: comandos,
      fotoMenu: foto,
    );
  }
  return null;
}

const Map<String, List<String>> kCatalogoPadrao = {
  'membros': [
    'menu', 'play', 'play2', 'sticker', 'figu', 'ping', 'infobot',
    'criador', 'creditos', 'tiktok', 'instagram', 'pinterest', 'wiki',
    'shazam', 'brat', 'take', 'toimg', 'afk', 'lembrete', 'mepontos',
    'rankpontos', 'casar', 'robo', 'eco', 'morse', 'megafone',
  ],
  'menuadm': [
    'ban', 'add', 'promover', 'rebaixar', 'fechar', 'abrir', 'antilink',
    'antiflood', 'bemvindo', 'marcar', 'linkgp', 'adv', 'bloqueio',
  ],
  'menudono': [
    'menudono', 'botoes', 'botoes_global', 'update', 'wisp', 'dust',
    'fotomenu', 'audimenu',
  ],
  'menuzoeira': ['modozoeira', 'avalie', 'fatos', 'adivinhacao'],
  'pets': ['pet', 'adotar', 'alimentar'],
  'menurpg': ['rpg', 'perfil', 'loja'],
};

// Outros bots no celular: qualquer pasta com index.js + package.json
// no topo do armazenamento/Downloads entra na lista do terminal.
List<Map<String, String>> detectarBots() {
  final bots = <Map<String, String>>[];
  final vistos = <String>{};
  for (final base in [
    '/storage/emulated/0',
    '/storage/emulated/0/Download',
    '/storage/emulated/0/Downloads',
  ]) {
    try {
      for (final item in Directory(base).listSync()) {
        if (item is! Directory || vistos.contains(item.path)) continue;
        if (File('${item.path}/index.js').existsSync() &&
            File('${item.path}/package.json').existsSync()) {
          vistos.add(item.path);
          var nome = item.path.split('/').last;
          final cfg = _lerConfig(File('${item.path}/config.js'));
          if ((cfg['nomeBot'] ?? '').isNotEmpty) nome = cfg['nomeBot']!;
          bots.add({'nome': nome, 'pasta': item.path});
        }
      }
    } catch (_) {}
  }
  bots.sort((a, b) => a['nome']!.compareTo(b['nome']!));
  return bots;
}

// ---------- Tela principal ----------

class TelaPrincipal extends StatefulWidget {
  const TelaPrincipal({super.key});

  @override
  State<TelaPrincipal> createState() => _TelaPrincipalState();
}

class _TelaPrincipalState extends State<TelaPrincipal>
    with WidgetsBindingObserver {
  BotInfo? _bot;
  bool _carregando = true;
  bool _semAcesso = false;
  bool _atualizacaoNova = false;
  bool _avisoDispensado = false;
  int _aba = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _verificar();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Voltou da tela de permissao ou do GitHub: confere de novo sozinho.
    if (state == AppLifecycleState.resumed) _verificar();
  }

  Future<void> _verificar() async {
    // Permissao conferida sempre, mesmo com o bot encontrado: sem ela
    // da pra enxergar a pasta, mas salvar a configuracao e negado.
    final acesso = await temAcessoArquivos();
    final bot = detectarBot();
    if (!mounted) return;
    setState(() {
      _bot = bot;
      _semAcesso = !acesso;
      _carregando = false;
    });
    if (bot != null) _conferirAtualizacao(bot);
  }

  // Ao abrir (e ao voltar pro app): guarda o commit instalado pra
  // verificacao periodica nativa, pede a checagem imediata que pode
  // gerar notificacao e mostra o aviso dentro do app se tiver nova.
  Future<void> _conferirAtualizacao(BotInfo bot) async {
    final local = commitLocalBot(bot.pasta.path);
    try {
      await _files.invokeMethod('saveUpdateState', {'localSha': local});
      await _files.invokeMethod('requestNotificationPermission');
      await _files.invokeMethod('checkUpdateNow');
    } catch (_) {}
    if (local == null) return;
    try {
      final cliente = HttpClient();
      final pedido = await cliente.getUrl(Uri.parse(kRepoApi));
      pedido.headers.set('User-Agent', 'AckApp');
      final resposta = await pedido.close();
      final corpo = await resposta.transform(utf8.decoder).join();
      cliente.close();
      final dados = jsonDecode(corpo);
      final remoto = dados is Map ? '${dados['sha'] ?? ''}' : '';
      if (!mounted || remoto.isEmpty) return;
      setState(() => _atualizacaoNova = remoto != local && !_avisoDispensado);
    } catch (_) {}
  }

  Future<void> _pedirAcesso() async {
    _aviso('Abrindo a permissao de arquivos do Android...');
    try {
      await _files.invokeMethod('requestAllFilesAccess');
    } catch (_) {
      _aviso('Nao deu pra abrir a permissao. Libere o acesso a todos os '
          'arquivos do AckApp nas configuracoes do celular.');
    }
  }

  void _aviso(String texto) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(texto)));
  }

  Future<void> _abrir(String url) async {
    _aviso('Abrindo...');
    final ok = await launchUrl(Uri.parse(url),
        mode: LaunchMode.externalApplication);
    if (!ok) _aviso('Nao deu pra abrir o link.');
  }

  // Botao flutuante da chave: explica pra pedir a chave de ativacao
  // direto ao dono e esperar a resposta, com botao pro privado dele.
  Future<void> _mostrarPedidoChave() async {
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Chave de ativacao'),
        content: const Text(
          'Va no numero do dono, peca a chave de ativacao do bot e '
          'espere o dono responder.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Fechar'),
          ),
          FilledButton.icon(
            onPressed: () {
              Navigator.pop(context);
              _abrir(kCriadorWhats);
            },
            icon: const Icon(Icons.chat),
            label: const Text('Chamar o dono no WhatsApp'),
          ),
        ],
      ),
    );
  }

  Future<void> _mostrarDustFiles() async {
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('DustFiles v3.7.0'),
        content: const Text(
          'Gerenciador de arquivos e editor de codigo do Benny, com '
          'DustRadio e DustMusic. Toque em Instalar: se o APK do '
          'DustFiles ja estiver nos Downloads, o instalador abre '
          'direto daqui.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Fechar'),
          ),
          FilledButton.icon(
            onPressed: () async {
              Navigator.pop(context);
              _aviso('Procurando o APK do DustFiles...');
              try {
                final r = await const MethodChannel('ackapp/files')
                    .invokeMethod<String>('installDustFiles');
                if (r == 'ok') {
                  _aviso('Abrindo o instalador do DustFiles...');
                } else if (r == 'permissao') {
                  _aviso('Libere instalar apps pelo AckApp e toque de novo.');
                } else {
                  _aviso('APK do DustFiles nao encontrado nos Downloads. '
                      'Baixe o DustFiles-APK no GitHub Actions uma vez e '
                      'depois instale direto por aqui.');
                }
              } catch (_) {
                _aviso('Nao deu pra abrir o instalador.');
              }
            },
            icon: const Icon(Icons.install_mobile),
            label: const Text('Instalar DustFiles'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bot = _bot;
    final tecladoAberto = MediaQuery.of(context).viewInsets.bottom > 0;
    return Scaffold(
      resizeToAvoidBottomInset: true,
      body: Stack(
        children: [
          SafeArea(
            child: _carregando
                ? const Center(child: CircularProgressIndicator())
                : bot == null
                    ? _telaSemBot()
                    : _telaComBot(bot),
          ),
          // Botoes flutuantes: GitHub so sem o bot no celular;
          // canal e chave de ativacao sempre.
          if (!tecladoAberto) Positioned(
            right: 14,
            bottom: bot == null ? 18 : 92,
            child: Column(
              children: [
                if (bot == null) ...[
                  _botaoFlutuante(
                    icone: Icons.code,
                    rotulo: 'GitHub',
                    cor: const Color(0xFF24292F),
                    aoTocar: () => _abrir(kRepoUrl),
                  ),
                  const SizedBox(height: 10),
                ],
                _botaoFlutuante(
                  icone: Icons.folder,
                  rotulo: 'DustFiles',
                  cor: kAzul,
                  aoTocar: _mostrarDustFiles,
                ),
                const SizedBox(height: 10),
                _botaoFlutuante(
                  icone: Icons.campaign,
                  rotulo: 'Canal',
                  cor: kRoxo,
                  aoTocar: () => _abrir(kCanalUrl),
                ),
                const SizedBox(height: 10),
                _botaoFlutuante(
                  icone: Icons.vpn_key,
                  rotulo: 'Chave',
                  cor: const Color(0xFF25D366),
                  aoTocar: _mostrarPedidoChave,
                ),
              ],
            ),
          ),
        ],
      ),
      bottomNavigationBar: bot == null
          ? null
          : NavigationBar(
              backgroundColor: kCartao,
              selectedIndex: _aba,
              onDestinationSelected: (i) => setState(() => _aba = i),
              destinations: [
                const NavigationDestination(
                    icon: Icon(Icons.home), label: 'Inicio'),
                const NavigationDestination(
                    icon: Icon(Icons.terminal), label: 'Terminal'),
                const NavigationDestination(
                    icon: Icon(Icons.list_alt), label: 'Comandos'),
                const NavigationDestination(
                    icon: Icon(Icons.settings), label: 'Config'),
                const NavigationDestination(
                    icon: Icon(Icons.system_update), label: 'Atualizar'),
              ],
            ),
    );
  }

  Widget _botaoFlutuante({
    required IconData icone,
    required String rotulo,
    required Color cor,
    required VoidCallback aoTocar,
  }) {
    return Column(
      children: [
        FloatingActionButton(
          heroTag: rotulo,
          backgroundColor: cor,
          foregroundColor: Colors.white,
          onPressed: aoTocar,
          child: Icon(icone),
        ),
        const SizedBox(height: 3),
        Text(rotulo,
            style: const TextStyle(fontSize: 11, color: kTextoFraco)),
      ],
    );
  }

  Widget _cabecalho(String titulo, String subtitulo) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(20, 22, 20, 20),
      decoration: const BoxDecoration(
        gradient: LinearGradient(colors: [kAzul, kRoxo]),
        borderRadius: BorderRadius.vertical(bottom: Radius.circular(24)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(titulo,
              style: const TextStyle(
                  fontSize: 28, fontWeight: FontWeight.bold)),
          const SizedBox(height: 4),
          Text(subtitulo, style: const TextStyle(fontSize: 14)),
          const SizedBox(height: 6),
          const Text('by Benny',
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
        ],
      ),
    );
  }

  Widget _telaSemBot() {
    return ListView(
      children: [
        _cabecalho('AckApp', 'Painel do AckermanBot'),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 24, 84, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(Icons.smart_toy_outlined,
                  size: 56, color: kRoxo),
              const SizedBox(height: 14),
              const Text('O AckermanBot nao esta neste celular',
                  style: TextStyle(
                      fontSize: 20, fontWeight: FontWeight.bold)),
              const SizedBox(height: 8),
              const Text(
                'Baixe o bot no GitHub pelo botao flutuante, instale no '
                'Termux seguindo o passo a passo de la e volte aqui: o '
                'AckApp reconhece a pasta do bot sozinho e mostra tudo.',
                style: TextStyle(color: kTextoFraco, height: 1.4),
              ),
              if (_semAcesso) ...[
                const SizedBox(height: 18),
                const Text(
                  'Se o bot ja esta no celular, libere o acesso a todos '
                  'os arquivos pro AckApp enxergar a pasta dele.',
                  style: TextStyle(color: kTextoFraco, height: 1.4),
                ),
                const SizedBox(height: 12),
                FilledButton.icon(
                  onPressed: _pedirAcesso,
                  icon: const Icon(Icons.folder_open),
                  label: const Text('Liberar acesso aos arquivos'),
                ),
              ],
              const SizedBox(height: 14),
              OutlinedButton.icon(
                onPressed: () {
                  _aviso('Procurando o bot no celular...');
                  _verificar();
                },
                icon: const Icon(Icons.refresh),
                label: const Text('Procurar de novo'),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _telaComBot(BotInfo bot) {
    final abas = <Widget>[
      _abaInicio(bot),
      _AbaTerminal(bot: bot),
      _AbaComandos(bot: bot),
      _AbaConfig(bot: bot, aoSalvar: _verificar),
      _AbaAtualizar(bot: bot),
    ];
    final indice = _aba >= abas.length ? 0 : _aba;
    return Column(
      children: [
        if (MediaQuery.of(context).viewInsets.bottom == 0)
          _cabecalho(bot.nomeBot, 'AckApp - painel do bot'),
        if (_semAcesso)
          Container(
            width: double.infinity,
            color: const Color(0xFF3A2A12),
            padding: const EdgeInsets.fromLTRB(16, 12, 84, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Falta a permissao de arquivos: sem ela o AckApp '
                  'enxerga o bot, mas nao consegue salvar a '
                  'configuracao nem a foto do menu.',
                  style: TextStyle(height: 1.35),
                ),
                const SizedBox(height: 8),
                FilledButton.icon(
                  onPressed: _pedirAcesso,
                  icon: const Icon(Icons.folder_open),
                  label: const Text('Liberar acesso aos arquivos'),
                ),
              ],
            ),
          ),
        if (_atualizacaoNova)
          Container(
            width: double.infinity,
            color: const Color(0xFF123A2A),
            padding: const EdgeInsets.fromLTRB(16, 12, 84, 12),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'Tem atualizacao nova do bot no GitHub. Mande '
                    '${bot.prefixo}update start no WhatsApp ou veja a aba '
                    'Atualizar.',
                    style: const TextStyle(height: 1.35),
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.close),
                  tooltip: 'Dispensar',
                  onPressed: () => setState(() {
                    _avisoDispensado = true;
                    _atualizacaoNova = false;
                  }),
                ),
              ],
            ),
          ),
        Expanded(child: abas[indice]),
      ],
    );
  }

  Widget _abaInicio(BotInfo bot) {
    final online = bot.sessaoRegistrada;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 18, 84, 24),
      children: [
        if (bot.fotoMenu != null)
          ClipRRect(
            borderRadius: BorderRadius.circular(18),
            child: Image.file(bot.fotoMenu!,
                height: 190, width: double.infinity, fit: BoxFit.cover),
          ),
        const SizedBox(height: 16),
        Card(
          color: kCartao,
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.circle,
                        size: 14,
                        color: online ? Colors.greenAccent : Colors.redAccent),
                    const SizedBox(width: 8),
                    Text(
                      online
                          ? 'Sessao conectada'
                          : 'Sessao nao conectada',
                      style: const TextStyle(
                          fontSize: 17, fontWeight: FontWeight.bold),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  online
                      ? 'O numero do bot esta pareado. Se o bot estiver '
                          'ligado no Termux, ele responde no WhatsApp.'
                      : 'Pareie o numero ligando o bot no Termux e '
                          'escolhendo codigo ou QrCode no menu azul.',
                  style: const TextStyle(color: kTextoFraco, height: 1.4),
                ),
                if (bot.ultimaAtividade != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    'Ultima atividade da sessao: '
                    '${_formatarData(bot.ultimaAtividade!)}',
                    style: const TextStyle(color: kTextoFraco),
                  ),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        Card(
          color: kCartao,
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _linhaInfo('Nome do bot', bot.nomeBot),
                _linhaInfo('Prefixo', bot.prefixo),
                if (bot.versao.isNotEmpty)
                  _linhaInfo('Versao', bot.versao),
                _linhaInfo('Pasta', bot.pasta.path),
                _linhaInfo(
                    'Comandos',
                    '${(bot.comandos.isEmpty ? kCatalogoPadrao : bot.comandos).values.fold<int>(0, (s, l) => s + l.length)} na lista'),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          onPressed: () {
            _aviso('Atualizando as informacoes...');
            _verificar();
          },
          icon: const Icon(Icons.refresh),
          label: const Text('Atualizar informacoes'),
        ),
      ],
    );
  }

  Widget _linhaInfo(String rotulo, String valor) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 130,
            child: Text(rotulo,
                style: const TextStyle(color: kTextoFraco)),
          ),
          Expanded(
            child: Text(valor,
                style: const TextStyle(fontWeight: FontWeight.w600)),
          ),
        ],
      ),
    );
  }

  String _formatarData(DateTime d) {
    String dois(int n) => n.toString().padLeft(2, '0');
    return '${dois(d.day)}/${dois(d.month)}/${d.year} '
        '${dois(d.hour)}:${dois(d.minute)}';
  }
}

// ---------- Comandos com busca ----------

class _AbaComandos extends StatefulWidget {
  final BotInfo bot;
  const _AbaComandos({required this.bot});

  @override
  State<_AbaComandos> createState() => _AbaComandosState();
}

class _AbaComandosState extends State<_AbaComandos> {
  String _busca = '';

  @override
  Widget build(BuildContext context) {
    final fonte =
        widget.bot.comandos.isEmpty ? kCatalogoPadrao : widget.bot.comandos;
    final grupos = fonte.entries
        .map((e) => MapEntry(
            e.key,
            e.value
                .where((c) =>
                    c.toLowerCase().contains(_busca.toLowerCase()))
                .toList()))
        .where((e) => e.value.isNotEmpty)
        .toList();
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 84, 8),
          child: TextField(
            decoration: const InputDecoration(
              hintText: 'Buscar comando...',
              prefixIcon: Icon(Icons.search),
              border: OutlineInputBorder(),
            ),
            onChanged: (v) => setState(() => _busca = v.trim()),
          ),
        ),
        Expanded(
          child: grupos.isEmpty
              ? const Center(
                  child: Text('Nenhum comando com esse nome.',
                      style: TextStyle(color: kTextoFraco)))
              : ListView(
                  padding: const EdgeInsets.fromLTRB(16, 8, 84, 24),
                  children: [
                    for (final grupo in grupos) ...[
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        child: Text(grupo.key.toUpperCase(),
                            style: const TextStyle(
                                color: kRoxo,
                                fontWeight: FontWeight.bold,
                                letterSpacing: 1.2)),
                      ),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final comando in grupo.value)
                            ActionChip(
                              label:
                                  Text('${widget.bot.prefixo}$comando'),
                              onPressed: () async {
                                await Clipboard.setData(ClipboardData(
                                    text:
                                        '${widget.bot.prefixo}$comando'));
                                if (context.mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                        content: Text(
                                            '${widget.bot.prefixo}$comando copiado')),
                                  );
                                }
                              },
                            ),
                        ],
                      ),
                    ],
                  ],
                ),
        ),
      ],
    );
  }
}

// ---------- Configuracao sem mexer em arquivo ----------

class _AbaConfig extends StatefulWidget {
  final BotInfo bot;
  final VoidCallback aoSalvar;
  const _AbaConfig({required this.bot, required this.aoSalvar});

  @override
  State<_AbaConfig> createState() => _AbaConfigState();
}

class _AbaConfigState extends State<_AbaConfig> {
  late final TextEditingController _nome =
      TextEditingController(text: widget.bot.config['nomeBot'] ?? '');
  late final TextEditingController _prefixo =
      TextEditingController(text: widget.bot.config['prefixo'] ?? '+');
  late final TextEditingController _nomeDono =
      TextEditingController(text: widget.bot.config['nomeDono'] ?? '');
  late final TextEditingController _numeroDono =
      TextEditingController(text: widget.bot.config['numeroDono'] ?? '');
  late final TextEditingController _numeroBot =
      TextEditingController(text: widget.bot.config['numeroBot'] ?? '');
  bool _salvando = false;

  @override
  void dispose() {
    _nome.dispose();
    _prefixo.dispose();
    _nomeDono.dispose();
    _numeroDono.dispose();
    _numeroBot.dispose();
    super.dispose();
  }

  void _aviso(String texto) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(texto)));
  }

  // Sem o acesso a todos os arquivos o Android nega salvar na pasta do
  // bot. Em vez do erro tecnico, explica e leva direto pra permissao.
  Future<bool> _garantirAcesso() async {
    if (await temAcessoArquivos()) return true;
    if (!mounted) return false;
    final liberar = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Falta a permissao de arquivos'),
        content: const Text(
          'Pra salvar na pasta do bot, o AckApp precisa do acesso a '
          'todos os arquivos. Toque em Liberar, ative a permissao na '
          'tela do Android e volte pra salvar de novo.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Agora nao'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Liberar'),
          ),
        ],
      ),
    );
    if (liberar == true) await pedirAcessoArquivos();
    return false;
  }

  void _erroAmigavel(Object e, String acao) {
    if (e is FileSystemException) {
      _aviso('Nao deu pra $acao: o Android negou o acesso a pasta do '
          'bot. Libere o acesso a todos os arquivos do AckApp e '
          'tente de novo.');
      _garantirAcesso();
    } else {
      _aviso('Nao deu pra $acao. Tente de novo.');
    }
  }

  // Troca so o valor do campo no config.js, preservando o resto do
  // arquivo (ativacao e o que mais estiver la).
  String _trocarCampo(String texto, String campo, String valor) {
    final limpo = valor.replaceAll("'", '').replaceAll('\\', '');
    final padrao = RegExp(campo + r"""\s*:\s*['"][^'"]*['"]""");
    if (padrao.hasMatch(texto)) {
      return texto.replaceFirst(padrao, "$campo: '$limpo'");
    }
    return texto;
  }

  Future<void> _salvar() async {
    if (_nome.text.trim().isEmpty || _prefixo.text.trim().isEmpty) {
      _aviso('Nome do bot e prefixo nao podem ficar vazios.');
      return;
    }
    if (!await _garantirAcesso()) return;
    if (!mounted) return;
    setState(() => _salvando = true);
    _aviso('Salvando a configuracao...');
    try {
      final arquivo = File('${widget.bot.pasta.path}/config.js');
      var texto = await arquivo.readAsString();
      texto = _trocarCampo(texto, 'nomeBot', _nome.text.trim());
      texto = _trocarCampo(texto, 'prefixo', _prefixo.text.trim());
      texto = _trocarCampo(texto, 'nomeDono', _nomeDono.text.trim());
      texto = _trocarCampo(texto, 'numeroDono',
          _numeroDono.text.replaceAll(RegExp(r'\D'), ''));
      texto = _trocarCampo(texto, 'numeroBot',
          _numeroBot.text.replaceAll(RegExp(r'\D'), ''));
      await arquivo.writeAsString(texto);
      _aviso('Configuracao salva. Reinicie o bot no Termux pra valer.');
      widget.aoSalvar();
    } catch (e) {
      _erroAmigavel(e, 'salvar');
    } finally {
      if (mounted) setState(() => _salvando = false);
    }
  }

  Future<void> _trocarFoto() async {
    if (!await _garantirAcesso()) return;
    _aviso('Escolha a nova foto do menu...');
    try {
      final escolhida =
          await ImagePicker().pickImage(source: ImageSource.gallery);
      if (escolhida == null) return;
      final destino = File('${widget.bot.pasta.path}/media/menu.jpg');
      await destino.parent.create(recursive: true);
      await File(escolhida.path).copy(destino.path);
      _aviso('Foto do menu trocada. Reinicie o bot pra aparecer.');
      widget.aoSalvar();
    } catch (e) {
      _erroAmigavel(e, 'trocar a foto');
    }
  }

  Widget _campo(String rotulo, TextEditingController controle,
      {TextInputType? teclado}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: TextField(
        controller: controle,
        keyboardType: teclado,
        decoration: InputDecoration(
          labelText: rotulo,
          border: const OutlineInputBorder(),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 18, 84, 24),
      children: [
        const Text('Configuracao do bot',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
        const SizedBox(height: 6),
        const Text(
          'Tudo pelo app, sem abrir arquivo. Depois de salvar, reinicie '
          'o bot no Termux.',
          style: TextStyle(color: kTextoFraco, height: 1.4),
        ),
        const SizedBox(height: 18),
        _campo('Nome do bot', _nome),
        _campo('Prefixo', _prefixo),
        _campo('Nome do dono', _nomeDono),
        _campo('Numero do dono (com DDD)', _numeroDono,
            teclado: TextInputType.phone),
        _campo('Numero do bot (com DDD)', _numeroBot,
            teclado: TextInputType.phone),
        FilledButton.icon(
          onPressed: _salvando ? null : _salvar,
          icon: const Icon(Icons.save),
          label: const Text('Salvar configuracao'),
        ),
        const SizedBox(height: 22),
        const Text('Foto do menu',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
        const SizedBox(height: 10),
        if (widget.bot.fotoMenu != null)
          ClipRRect(
            borderRadius: BorderRadius.circular(16),
            child: Image.file(widget.bot.fotoMenu!,
                height: 170, width: double.infinity, fit: BoxFit.cover),
          ),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          onPressed: _trocarFoto,
          icon: const Icon(Icons.photo_library),
          label: const Text('Trocar foto do menu'),
        ),
      ],
    );
  }
}

// ---------- Atualizacao pelo GitHub ----------

class _AbaAtualizar extends StatefulWidget {
  final BotInfo bot;
  const _AbaAtualizar({required this.bot});

  @override
  State<_AbaAtualizar> createState() => _AbaAtualizarState();
}

class _AbaAtualizarState extends State<_AbaAtualizar> {
  String _estado = 'Toque pra verificar se tem atualizacao no GitHub.';
  bool _verificando = false;

  String? _commitLocal() => commitLocalBot(widget.bot.pasta.path);

  Future<void> _verificar() async {
    setState(() {
      _verificando = true;
      _estado = 'Verificando no GitHub...';
    });
    try {
      final cliente = HttpClient();
      final pedido = await cliente.getUrl(Uri.parse(kRepoApi));
      pedido.headers.set('User-Agent', 'AckApp');
      final resposta = await pedido.close();
      final corpo = await resposta.transform(utf8.decoder).join();
      cliente.close();
      final dados = jsonDecode(corpo);
      final remoto = dados is Map ? '${dados['sha'] ?? ''}' : '';
      final local = _commitLocal();
      if (!mounted) return;
      setState(() {
        if (remoto.isEmpty) {
          _estado = 'Nao deu pra ler a versao do GitHub agora.';
        } else if (local == null) {
          _estado = 'Versao mais nova no GitHub: '
              '${remoto.substring(0, 7)}. Nao achei a versao local '
              'pra comparar; use o comando de atualizacao do bot.';
        } else if (local == remoto) {
          _estado = 'O bot ja esta na versao mais nova do GitHub.';
        } else {
          _estado = 'Tem atualizacao nova no GitHub '
              '(${remoto.substring(0, 7)}). Mande '
              '${widget.bot.prefixo}update start no WhatsApp ou rode '
              'o comando abaixo no Termux.';
        }
      });
    } catch (e) {
      if (mounted) {
        setState(() => _estado =
            'Sem internet ou GitHub fora do ar. Tente de novo.');
      }
    } finally {
      if (mounted) setState(() => _verificando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final comando = 'cd ${widget.bot.pasta.path} && '
        'git -c safe.directory=* pull --ff-only';
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 18, 84, 24),
      children: [
        const Text('Atualizacao',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
        const SizedBox(height: 10),
        Text(_estado,
            style: const TextStyle(color: kTextoFraco, height: 1.4)),
        const SizedBox(height: 16),
        FilledButton.icon(
          onPressed: _verificando ? null : _verificar,
          icon: const Icon(Icons.cloud_download),
          label: const Text('Verificar atualizacao'),
        ),
        const SizedBox(height: 22),
        const Text('Atualizar pelo Termux',
            style: TextStyle(fontWeight: FontWeight.bold)),
        const SizedBox(height: 8),
        SelectableText(comando,
            style: const TextStyle(color: kTextoFraco)),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          onPressed: () async {
            await Clipboard.setData(ClipboardData(text: comando));
            if (context.mounted) {
              ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                  content: Text('Comando copiado')));
            }
          },
          icon: const Icon(Icons.copy),
          label: const Text('Copiar comando'),
        ),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          onPressed: () => launchUrl(Uri.parse(kRepoUrl),
              mode: LaunchMode.externalApplication),
          icon: const Icon(Icons.open_in_new),
          label: const Text('Abrir o GitHub do bot'),
        ),
      ],
    );
  }
}

// ---------- Terminal dentro do app (varias sessoes) ----------

const MethodChannel _terminal = MethodChannel('ackapp/terminal');

class _AbaTerminal extends StatefulWidget {
  final BotInfo bot;
  const _AbaTerminal({required this.bot});

  @override
  State<_AbaTerminal> createState() => _AbaTerminalState();
}

class _AbaTerminalState extends State<_AbaTerminal> {
  final TextEditingController _entrada = TextEditingController();
  final ScrollController _rolagem = ScrollController();
  List<String> _sessoes = [];
  String? _ativa;
  String _saida = '';
  Timer? _timer;
  int _contador = 0;
  bool _reiniciando = false;
  bool _atualizandoBot = false;

  @override
  void initState() {
    super.initState();

    _atualizarSessoes();
    _timer = Timer.periodic(
        const Duration(milliseconds: 800), (_) => _atualizarSaida());
  }

  @override
  void dispose() {
    _timer?.cancel();
    _entrada.dispose();
    _rolagem.dispose();
    super.dispose();
  }

  void _aviso(String texto) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(texto)));
  }

  Future<void> _atualizarSessoes() async {
    try {
      final lista =
          await _terminal.invokeListMethod<String>('listSessions') ?? [];
      if (!mounted) return;
      setState(() {
        _sessoes = lista;
        if (_ativa == null && lista.isNotEmpty) _ativa = lista.first;
        if (_ativa != null && !lista.contains(_ativa)) {
          _ativa = lista.isEmpty ? null : lista.first;
        }
      });
    } catch (_) {}
  }

  Future<void> _atualizarSaida() async {
    final id = _ativa;
    if (id == null) return;
    try {
      final texto =
          await _terminal.invokeMethod<String>('getOutput', {'id': id}) ?? '';
      if (!mounted || texto == _saida) return;
      setState(() => _saida = texto);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_rolagem.hasClients) {
          _rolagem.jumpTo(_rolagem.position.maxScrollExtent);
        }
      });
    } catch (_) {}
    _atualizarSessoes();
  }

  Future<void> _novaSessao({String? pasta, String? comando, String? nome}) async {
    _contador++;
    final id = nome ?? 'Sessao $_contador';
    _aviso('Abrindo $id...');
    try {
      await _terminal.invokeMethod('startSession', {
        'id': id,
        'cwd': pasta ?? widget.bot.pasta.path,
        'command': comando,
      });
      setState(() {
        _ativa = id;
        _saida = '';
      });
      await _atualizarSessoes();
      await _atualizarSaida();
    } catch (e) {
      _aviso('Nao deu pra abrir a sessao. Tente de novo.');
    }
  }

  Future<void> _ligarBot(Map<String, String> bot) async {
    // Ambiente embutido no app: na primeira vez instala o nodejs e
    // as dependencias do bot sozinho; depois so liga direto.
    await _novaSessao(
      pasta: bot['pasta'],
      nome: bot['nome'],
      comando: 'echo Ligando ${bot['nome']}...; '
          'if ! command -v node >/dev/null 2>&1; then '
          'echo "Primeira vez: instalando nodejs e dependencias '
          '(demora um pouco)..."; pkg update; '
          'pkg install -y nodejs ffmpeg git python yt-dlp; fi; '
          'if [ ! -d node_modules ]; then '
          'echo "Instalando as dependencias do bot..."; '
          'npm install --no-bin-links; fi; '
          'node index.js',
    );
  }


  String get _pastaBot => widget.bot.pasta.path;

  Future<void> _reiniciarBot() async {
    if (_reiniciando) return;
    setState(() => _reiniciando = true);
    _aviso('Reiniciando o AckermanBot...');
    try {
      // Para a sessao do bot (se estiver ligada) e liga de novo na
      // mesma sessao. Config, foto do menu e sessao do WhatsApp
      // (QrCode) nao sao tocados.
      try {
        await _terminal.invokeMethod('stopSession', {'id': 'AckermanBot'});
      } catch (_) {}
      await Future<void>.delayed(const Duration(milliseconds: 1200));
      if (!mounted) return;
      await _ligarBot({'nome': 'AckermanBot', 'pasta': _pastaBot});
    } finally {
      if (mounted) setState(() => _reiniciando = false);
    }
  }

  Future<void> _atualizarBot() async {
    if (_atualizandoBot) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Atualizar o bot?'),
        content: const Text(
            'Baixa a versao nova do GitHub (igual ao update do bot). '
            'Seu config, a foto do menu e a sessao do WhatsApp '
            'continuam como estao. Se o bot estiver ligado, '
            'reinicie ele depois que terminar.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancelar')),
          FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Atualizar')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _atualizandoBot = true);
    _aviso('Atualizando o bot pelo GitHub...');
    // Backup do que a pessoa personalizou, pull so avancando
    // (ff-only) e restaura por cima. QrCode/sessao e dados nao
    // entram no git e nao sao apagados.
    final comando = 'echo "Atualizando o AckermanBot..."; '
        'if [ ! -d .git ]; then '
        'echo "Esta pasta nao veio do GitHub (sem .git). '
        'Baixe o bot pelo GitHub pra atualizar por aqui."; '
        'else '
        'BK=\$(mktemp -d); '
        'cp -f config.js "\$BK/config.js" 2>/dev/null; '
        'mkdir -p "\$BK/media" "\$BK/dono"; '
        'cp -f media/menu.jpg "\$BK/media/menu.jpg" 2>/dev/null; '
        'cp -f dono/iabot.js "\$BK/dono/iabot.js" 2>/dev/null; '
        'cp -f dono/subdonos.json "\$BK/dono/subdonos.json" 2>/dev/null; '
        'git -c safe.directory=* checkout -- config.js media/menu.jpg '
        '2>/dev/null; '
        'if git -c safe.directory=* pull --ff-only origin main; then '
        'cp -f "\$BK/config.js" config.js 2>/dev/null; '
        'cp -f "\$BK/media/menu.jpg" media/menu.jpg 2>/dev/null; '
        'cp -f "\$BK/dono/iabot.js" dono/iabot.js 2>/dev/null; '
        'cp -f "\$BK/dono/subdonos.json" dono/subdonos.json 2>/dev/null; '
        'if [ ! -d node_modules ]; then '
        'echo "Instalando as dependencias..."; '
        'npm install --no-bin-links; fi; '
        'echo "Bot atualizado. Toque em Reiniciar bot pra usar a '
        'versao nova."; '
        'else '
        'cp -f "\$BK/config.js" config.js 2>/dev/null; '
        'cp -f "\$BK/media/menu.jpg" media/menu.jpg 2>/dev/null; '
        'echo "Nao deu pra atualizar (sem internet ou mudanca local '
        'conflitando). Nada foi apagado."; '
        'fi; '
        'rm -rf "\$BK"; '
        'fi';
    try {
      // Sessao propria pra nao derrubar o bot que esta rodando.
      try {
        await _terminal.invokeMethod('stopSession', {'id': 'Atualizar bot'});
      } catch (_) {}
      await Future<void>.delayed(const Duration(milliseconds: 400));
      await _novaSessao(
          pasta: _pastaBot, nome: 'Atualizar bot', comando: comando);
    } finally {
      if (mounted) setState(() => _atualizandoBot = false);
    }
  }

  Future<void> _enviar() async {
    final id = _ativa;
    final texto = _entrada.text;
    if (id == null || texto.isEmpty) return;
    _entrada.clear();
    try {
      await _terminal
          .invokeMethod('sendInput', {'id': id, 'text': '$texto\n'});
    } catch (_) {
      _aviso('Nao deu pra enviar o comando.');
    }
    _atualizarSaida();
  }

  Future<void> _parar(String id) async {
    _aviso('Parando $id...');
    try {
      await _terminal.invokeMethod('stopSession', {'id': id});
    } catch (_) {}
    await _atualizarSessoes();
    _atualizarSaida();
  }

  @override
  Widget build(BuildContext context) {
    final teclado = MediaQuery.of(context).viewInsets.bottom > 0;
    // Cabecalho curto e botoes colados na tela do terminal, pra
    // sobrar o maximo de altura pra saida do bot.
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
          child: Row(
            children: [
              const Text('Terminal',
                  style:
                      TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
              const SizedBox(width: 8),
              if (!teclado)
                const Expanded(
                  child: Text(
                    'Bot ligado aqui continua rodando pela notificacao.',
                    style: TextStyle(color: kTextoFraco, fontSize: 12),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton.icon(
                onPressed: () => _ligarBot({
                  'nome': 'AckermanBot',
                  'pasta': widget.bot.pasta.path,
                }),
                icon: const Icon(Icons.play_arrow),
                label: const Text('Ligar AckermanBot'),
              ),
              OutlinedButton.icon(
                onPressed: () => _novaSessao(),
                icon: const Icon(Icons.add),
                label: const Text('Nova sessao'),
              ),
            ],
          ),
        ),
        if (_sessoes.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Wrap(
                spacing: 8,
                children: [
                  for (final id in _sessoes)
                    ChoiceChip(
                      label: Text(id),
                      selected: id == _ativa,
                      onSelected: (_) {
                        setState(() {
                          _ativa = id;
                          _saida = '';
                        });
                        _atualizarSaida();
                      },
                    ),
                ],
              ),
            ),
          ),
        // Reiniciar e Atualizar colados na tela do terminal.
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
          child: Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  onPressed: _reiniciando ? null : _reiniciarBot,
                  icon: _reiniciando
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.restart_alt),
                  label: const Text('Reiniciar bot'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _atualizandoBot ? null : _atualizarBot,
                  icon: _atualizandoBot
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.system_update),
                  label: const Text('Atualizar bot'),
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: Container(
            width: double.infinity,
            margin: const EdgeInsets.fromLTRB(12, 8, 12, 8),
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: Colors.black,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: kRoxo.withValues(alpha: 0.5)),
            ),
            child: _ativa == null
                ? const Text(
                    'Nenhuma sessao aberta. Toque em Ligar ou Nova sessao.',
                    style: TextStyle(color: kTextoFraco))
                : SingleChildScrollView(
                    controller: _rolagem,
                    child: SelectableText(
                      _saida.isEmpty ? '...' : _saida,
                      style: const TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 12.5,
                          height: 1.3,
                          color: Color(0xFFB7F7C5)),
                    ),
                  ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _entrada,
                  enabled: _ativa != null,
                  decoration: const InputDecoration(
                    hintText: 'Digite o comando...',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                  onSubmitted: (_) => _enviar(),
                ),
              ),
              const SizedBox(width: 8),
              IconButton.filled(
                onPressed: _ativa == null ? null : _enviar,
                icon: const Icon(Icons.send),
              ),
              if (_ativa != null)
                IconButton(
                  onPressed: () => _parar(_ativa!),
                  icon: const Icon(Icons.stop_circle_outlined),
                  tooltip: 'Parar sessao',
                ),
            ],
          ),
        ),
      ],
    );
  }
}
