# AckApp

Painel do AckermanBot no celular, by Benny. Sem servidor: o app le a pasta
do bot no proprio aparelho.

- Detecta se o AckermanBot esta no celular; se nao estiver, mostra o aviso
  pra baixar e os botoes flutuantes do GitHub, do criador e do canal.
- Com o bot no celular, mostra status da sessao, comandos com busca,
  configuracao (prefixo, nome do bot e foto do menu), area do dono e
  verificacao de atualizacao pelo GitHub.
- Botoes flutuantes do canal e do dono sempre visiveis.

Versao 0.3.0. O APK e compilado pelo GitHub Actions (artefato AckApp-APK).

- v0.3.0: logo oficial do AckApp (asas e espada azul/roxo) como icone
  do app em todos os tamanhos; o app reconhece a pasta do bot mesmo se
  a pessoa renomear a pasta pro nome que escolheu pro bot.

- v0.2.0: permissao de acesso a todos os arquivos conferida antes de ler
  e de salvar (sem ela o Android negava salvar a configuracao), com
  aviso amigavel e botao pra liberar; notificacao quando sai atualizacao
  nova do bot no GitHub (verificacao ao abrir e periodica, a cada 6h).
