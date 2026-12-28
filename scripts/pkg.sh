#!/data/data/com.ackapp/files/usr/bin/sh
# pkg - comando de pacotes do AckApp.
# Quem trabalha de verdade e o ack-pkg (ele corrige o caminho dos
# pacotes oficiais pro prefixo do AckApp). Este arquivo so repassa.
# Uso: pkg update | pkg install nodejs | pkg --version
exec "$(dirname "$0")/ack-pkg" "$@"
