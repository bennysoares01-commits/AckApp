# AckApp

Painel do AckermanBot no celular, by Benny. Sem servidor: o app le a pasta
do bot no proprio aparelho.

- Detecta se o AckermanBot esta no celular; se nao estiver, mostra o aviso
  pra baixar e os botoes flutuantes do GitHub, do criador e do canal.
- Com o bot no celular, mostra status da sessao, comandos com busca,
  configuracao (prefixo, nome do bot e foto do menu) e verificacao de
  atualizacao pelo GitHub.
- Botoes flutuantes do canal e da chave de ativacao sempre visiveis: o
  da chave mostra o aviso pra pedir a chave ao dono e esperar a
  resposta, com botao direto pro WhatsApp privado dele.

Versao 0.6.0. O APK e compilado pelo GitHub Actions (artefato AckApp-APK).

- v0.6.0: terminal dentro do app com varias sessoes pra ligar o bot
  (e outros bots detectados no celular), notificacao na barra pra
  deixar ligado e sair do app; notificacao de atualizacao com X pra
  dispensar (so volta se sair outra nova); bolinha flutuante do
  DustFiles v3.7.0. Quem nao quiser usar o app pode baixar o bot
  normalmente pelo GitHub e usar o Termux como sempre.

- v0.5.0: area do dono/gerar chave removida do app; no lugar, botao
  flutuante Chave que mostra o aviso pra pedir a chave de ativacao ao
  dono, esperar a resposta e chamar ele direto no WhatsApp.

- v0.4.0: o APK sai com nome bonito: AckApp.apk (celular novo) e
  AckApp-antigo.apk (celular antigo), sem o nome tecnico do Flutter.

- v0.3.0: logo oficial do AckApp (asas e espada azul/roxo) como icone
  do app em todos os tamanhos; o app reconhece a pasta do bot mesmo se
  a pessoa renomear a pasta pro nome que escolheu pro bot.

- v0.2.0: permissao de acesso a todos os arquivos conferida antes de ler
  e de salvar (sem ela o Android negava salvar a configuracao), com
  aviso amigavel e botao pra liberar; notificacao quando sai atualizacao
  nova do bot no GitHub (verificacao ao abrir e periodica, a cada 6h).

## v0.9.1
- Bolinha flutuante do DustFiles removida a pedido do Benny.
  Restam GitHub (sem o bot), Canal e Chave.

## v0.9.0
- Terminal com tela bem maior: cabecalho curto, saida ocupando
  quase toda a altura e largura, campo de comando compacto.
- Botao Reiniciar bot colado na tela do terminal: para a sessao
  do AckermanBot e liga de novo, sem tocar em config, foto do
  menu nem sessao do WhatsApp.
- Botao Atualizar bot do lado: baixa a versao nova do GitHub
  (pull --ff-only, igual ao update do bot) guardando e
  restaurando config.js, media/menu.jpg, dono/iabot.js e
  dono/subdonos.json; sessao (QrCode) e dados nao sao apagados.
  Roda em sessao propria, sem derrubar o bot ligado; depois e
  so tocar em Reiniciar bot.

## v0.7.0
- Teclado acompanha o terminal (cabecalho e botoes flutuantes somem com o teclado aberto).
- Terminal so com Ligar AckermanBot + Nova sessao.
- DustFiles: botao Instalar abre o instalador direto do app usando o APK nos Downloads.

## v0.8.1
- Corrige a compilacao no GitHub Actions: o lint
  ExpiredTargetSdkVersion reprovava o targetSdk 28 (obrigatorio pro
  ambiente embutido executar os binarios). Esse lint foi desligado no
  build, mantendo o targetSdk 28. Resto igual a v0.8.0.

## v0.8.0
- Ambiente de verdade embutido no app, igual WispMux: bootstrap
  (bash/apt/pkg) dentro do APK, extraido na primeira abertura do
  terminal. Ligar AckermanBot instala nodejs e dependencias na
  primeira vez e roda o bot la dentro; sessoes e notificacao na
  barra mantem ligado ao sair do app.
- Pacote do app virou com.ackapp (mesmo tamanho do caminho gravado
  nos binarios do ambiente): desinstalar o AckApp antigo antes de
  instalar o novo. Bot, sessao e config no armazenamento ficam.
- So arm64 (celular novo): o ambiente embutido e aarch64.
