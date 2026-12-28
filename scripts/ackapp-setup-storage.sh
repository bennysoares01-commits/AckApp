#!/data/data/com.ackapp/files/usr/bin/sh
# ackapp-setup-storage - acesso aos arquivos do celular no AckApp.
#
# Cria ~/storage com links pras pastas do celular (downloads, dcim,
# pictures, music, movies, shared). Se o Android ainda nao liberou o
# acesso a todos os arquivos pro AckApp, abre a tela de permissao.

PREFIX="${PREFIX:-/data/data/com.ackapp/files/usr}"
HOME="${HOME:-/data/data/com.ackapp/files/home}"
case "$PREFIX" in *com.termux*) PREFIX="/data/data/com.ackapp/files/usr" ;; esac
case "$HOME" in *com.termux*) HOME="/data/data/com.ackapp/files/home" ;; esac
export PREFIX HOME

RAIZ="/storage/emulated/0"

criar_links() {
    mkdir -p "$HOME/storage" 2>/dev/null
    ln -sfn "$RAIZ" "$HOME/storage/shared" 2>/dev/null
    for par in "Download downloads" "Downloads downloads" "DCIM dcim" \
               "Pictures pictures" "Music music" "Movies movies" \
               "Documents documents"; do
        set -- $par
        if [ -d "$RAIZ/$1" ]; then
            ln -sfn "$RAIZ/$1" "$HOME/storage/$2" 2>/dev/null
        fi
    done
    # O bot costuma ficar em Download ou Downloads: garante o link
    # downloads apontando pra pasta que existir.
    if [ ! -e "$HOME/storage/downloads" ]; then
        ln -sfn "$RAIZ/Download" "$HOME/storage/downloads" 2>/dev/null
    fi
}

criar_links

if ls "$RAIZ" >/dev/null 2>&1; then
    echo "Acesso aos arquivos liberado. Pastas em ~/storage:"
    ls "$HOME/storage" 2>/dev/null
    exit 0
fi

echo "AckApp: pedindo acesso aos arquivos do celular..."
AM="/system/bin/am"
"$AM" start -a android.settings.MANAGE_APP_ALL_FILES_ACCESS_PERMISSION \
    -d "package:com.ackapp" >/dev/null 2>&1 || \
"$AM" start -a android.settings.MANAGE_ALL_FILES_ACCESS_PERMISSION \
    >/dev/null 2>&1

echo "Ative o acesso a todos os arquivos pro AckApp e volte pra ca."
echo "Se a tela nao abriu: Configuracoes > Apps > AckApp >"
echo "Permissoes > Arquivos. Depois rode de novo:"
echo "  ackapp-setup-storage"
