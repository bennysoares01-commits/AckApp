#!/data/data/com.ackapp/files/usr/bin/sh
# ack-setup - abertura do terminal do AckApp (v0.8)
#
# O ambiente vem embutido no app (bootstrap + pkg). Nada instala
# sozinho na abertura de uma sessao comum: a pessoa instala o que
# precisar com pkg install. O botao "Ligar AckermanBot" do app
# instala nodejs e as dependencias na primeira vez, sozinho.
#
# Uso: ack-setup           banner + dicas
#      ack-setup --banner  so o banner (abertura da sessao)
#      ack-setup --quiet   so garante pkg/atalhos (primeira abertura)

PREFIX="${PREFIX:-/data/data/com.ackapp/files/usr}"
HOME="${HOME:-/data/data/com.ackapp/files/home}"
case "$PREFIX" in *com.termux*) PREFIX="/data/data/com.ackapp/files/usr" ;; esac
case "$HOME" in *com.termux*) HOME="/data/data/com.ackapp/files/home" ;; esac
export PREFIX HOME
ACK_VERSION="0.8.0"

BLUE='\033[1;36m'; PURPLE='\033[1;35m'; OFF='\033[0m'

banner() {
    printf '\n%b' "$BLUE"
    printf '     _        _    _                 \n'
    printf '    / \\   ___| | _/ \\   _ __  _ __  \n'
    printf '   / _ \\ / __| |/ / _ \\ |  _ \\|  _ \\ \n'
    printf '  / ___ \\ (__|   < ___ \\| |_) | |_) |\n'
    printf ' /_/   \\_\\___|_|\\_/_/  \\_\\ .__/| .__/ \n'
    printf '                          |_|   |_|    \n'
    printf '%b  by: Benny\n' "$PURPLE"
    printf '%b  AckApp v%s - terminal do bot\n\n' "$OFF" "$ACK_VERSION"
}

tips() {
    printf '  Instale o que precisar, do seu jeito:\n'
    printf '    pkg update\n'
    printf '    pkg install nodejs python ffmpeg git\n'
    printf '    pkg install yt-dlp\n'
    printf '  Acesso aos arquivos: ackapp-setup-storage\n'
    printf '  Atalho do bot: ackerman\n\n'
}

ensure_env() {
    if [ -d "$PREFIX/bin" ] && [ -w "$PREFIX/bin" ]; then
        ln -sf ack-pkg "$PREFIX/bin/pkg" 2>/dev/null
        chmod +x "$PREFIX/bin/ackapp-setup-storage" 2>/dev/null
    fi
    if ! grep -q "AckApp banner" "$HOME/.bashrc" 2>/dev/null; then
        {
            printf '\n# AckApp banner\n'
            printf 'if [ -z "$ACKAPP_BANNER" ]; then\n'
            printf '    export ACKAPP_BANNER=1\n'
            printf '    ack-setup --banner\n'
            printf 'fi\n'
            printf '# AckApp atalhos\n'
            printf 'alias ackerman="cd ~/storage/downloads/AckermanBot-md 2>/dev/null || cd /storage/emulated/0/Download/AckermanBot-md; node index.js"\n'
        } >> "$HOME/.bashrc"
    fi
    touch "$HOME/.ackapp-setup-done" 2>/dev/null
    return 0
}

case "$1" in
    --banner)
        banner
        tips
        ;;
    --quiet)
        ensure_env
        ;;
    --version|-v|version)
        echo "AckApp v$ACK_VERSION - by: Benny"
        ;;
    *)
        banner
        tips
        ensure_env
        ;;
esac
