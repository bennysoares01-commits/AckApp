#!/data/data/com.ackapp/files/usr/bin/sh
# ack-pkg - instalador de pacotes do AckApp
#
# Por que ele existe: os pacotes oficiais trazem o caminho
# /data/data/com.termux gravado dentro dos arquivos. Como "com.ackapp"
# tem exatamente o mesmo tamanho de "com.termux" (10 caracteres), da pra
# corrigir esse caminho dentro de qualquer arquivo, inclusive binarios,
# sem quebrar nada. O ack-pkg baixa os .deb oficiais com o apt (so
# download), corrige o caminho e instala no prefixo do AckApp.
#
# Uso pelo comando pkg (ack-pkg e o mesmo):
#      pkg update
#      pkg install <pacote> [pacote...]
#      pkg upgrade | pkg search <texto> | pkg list-installed
#      pkg remove <pacote> | pkg show <pacote> | pkg --version
#      ack-pkg repair   (corrige status quebrado de instalacoes antigas)
#
# v1.0: copia atomica arquivo a arquivo (temporario na mesma pasta
# + rename por cima). O cp -a direto da v0.9 sobrescrevia no lugar:
# no pkg upgrade, bin/bash e bin/dash em uso davam "Text file busy",
# o am.apk somente-leitura dava "Permission denied" e biblioteca
# copiada pela metade fazia os proximos comandos darem
# "Segmentation fault" (termux-exec). Rename troca o arquivo
# inteiro de uma vez: processo rodando continua no arquivo antigo,
# arquivo somente-leitura e substituido sem precisar escrever nele
# e nenhum comando enxerga arquivo pela metade. Se mesmo assim um
# pacote da base (bash, dash, termux-exec, termux-am) falhar, vira
# aviso explicado em portugues e o upgrade termina limpo, sem
# registrar pacote meio-instalado; e so fechar, abrir e rodar
# pkg upgrade de novo.
#
# v0.9: pacote vazio/meta (ex.: vulkan-icd, 740 B, so dependencias,
# nenhum arquivo) agora e REGISTRADO como instalado em vez de erro:
# antes ele nunca registrava, o apt via dependencia quebrada pra
# sempre e recusava baixar qualquer outra coisa (nem libc++).
# pkg install tambem nao e mais refem de dependencia quebrada alheia:
# se o apt recusar o download, cai pra apt-get download dos pacotes
# pedidos + dependencias faltantes e instala o que baixar. E antes
# de instalar pacote novo, garante a libc++ atual (a do ambiente
# inicial era velha pros pacotes de hoje: node/ffmpeg instalavam mas
# nao abriam, "cannot locate symbol __ndk113__hash_memory").
#
# v0.7/v0.8: estilo manual de verdade. Nada instala sozinho na abertura:
# a pessoa instala o que quiser com pkg install. O comando pkg e
# criado/mantido por este script (link pra ack-pkg), a versao
# aparece no banner e em `pkg --version` pra saber qual script esta
# rodando no aparelho, e cada pacote instalado registra a lista de
# arquivos pra `pkg remove` funcionar. Se a extracao do .deb vier
# vazia, tenta de novo pelo tar do pacote antes de desistir.
#
# v0.6: a deteccao da raiz dos arquivos NAO usa mais find -path.
# No aparelho (v0.5) todo pacote falhava com "nao achei os arquivos"
# mas a listagem do proprio erro mostrava o caminho existindo:
# $stage/data/data/data/com.termux/files/usr. O find do bootstrap
# nao casou o -path '*/com.termux/files/usr' (o find simples da
# listagem, com -maxdepth, funcionava). Agora testa direto com
# [ -d ... ] uma lista de candidatos comecando pelo caminho real
# confirmado no aparelho; find so como ultimo recurso, sem -path.
#
# v0.4: a copia dos arquivos do .deb pro prefixo era feita com pipe
# de tar e, se ela falhasse no aparelho, o erro ficava escondido: o
# pacote era registrado como instalado e o log dizia sucesso, mas
# nenhum arquivo chegava em $PREFIX/bin (node/python "not installed"
# mesmo com o setup dizendo OK). Agora a raiz dos arquivos e detectada
# no .deb extraido, a copia e com cp -a conferindo quantos arquivos
# foram copiados e se eles existem no destino, e qualquer falha vira
# ERRO visivel sem registrar status. Nunca mais "instalado" sem copiar.
#
# v0.3: correcao de caminho com sed (o bootstrap nao tem perl, entao a
# v0.2 nao corrigia nada e o postinst falhava); status do dpkg sempre
# substituido pela versao EXATA do .deb instalado, com epoch (a v0.2
# mantinha a versao velha do bootstrap e o apt via dependencia
# quebrada depois); postinsts rodam depois que todos os arquivos ja
# estao no lugar.

PREFIX="${PREFIX:-/data/data/com.ackapp/files/usr}"
HOME="${HOME:-/data/data/com.ackapp/files/home}"
# Se o ambiente herdado apontar pra outro app, corrige: os
# arquivos tem que ir pro prefixo do AckApp, nunca pra fora dele.
case "$PREFIX" in *com.termux*) PREFIX="/data/data/com.ackapp/files/usr" ;; esac
case "$HOME" in *com.termux*) HOME="/data/data/com.ackapp/files/home" ;; esac
export PREFIX HOME
ACK_VERSION="0.8.0"
CACHE="$HOME/.ackapp-cache/debs"
TMP="$HOME/.ackapp-cache/tmp"
STATUS="$PREFIX/var/lib/dpkg/status"
mkdir -p "$CACHE" "$TMP"
export DEBIAN_FRONTEND=noninteractive

log() { printf '\033[1;36m[ack-pkg]\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33m[ack-pkg] aviso:\033[0m %s\n' "$*"; }
err() { printf '\033[1;31m[ack-pkg] ERRO:\033[0m %s\n' "$*" >&2; }

is_base_pkg() {
    # Pacotes da base que ficam em uso o tempo todo (shell e
    # ajudantes internos). Com a copia por rename eles atualizam
    # sem quebrar a sessao; se ainda assim falharem, o upgrade
    # avisa e segue em vez de terminar com erro vermelho.
    case "$1" in
        bash|dash|termux-exec|termux-am) return 0 ;;
        *) return 1 ;;
    esac
}

ensure_pkg_link() {
    # O comando pkg e este mesmo script: mantem o link em $PREFIX/bin
    # pra quem atualizou o APK por cima (o bootstrap antigo nao tinha
    # pkg) ganhar o comando sem precisar apagar os dados do app.
    if [ -d "$PREFIX/bin" ] && [ -w "$PREFIX/bin" ]; then
        ln -sf ack-pkg "$PREFIX/bin/pkg" 2>/dev/null
    fi
    return 0
}

usage() {
    cat <<EOF
AckApp pkg $ACK_VERSION - by: Benny
Uso:
  pkg update                  atualiza a lista de pacotes
  pkg install <pacote>...     instala (ex.: pkg install nodejs)
  pkg upgrade                 atualiza os pacotes instalados
  pkg search <texto>          procura pacote
  pkg list-installed          lista o que esta instalado
  pkg show <pacote>           mostra detalhes do pacote
  pkg remove <pacote>...      remove pacote instalado pelo pkg
  pkg clean                   limpa o cache de downloads
  pkg --version               mostra a versao deste script
  ack-pkg repair             corrige dependencias quebradas
EOF
}

fix_paths() {
    # Corrige com.termux -> com.ackapp em todos os arquivos de uma arvore.
    # Mesmo tamanho, entao binarios ELF continuam validos. GNU sed trata
    # binario (inclusive bytes NUL) e nao mexe no tamanho do arquivo.
    # So mexe nos arquivos que realmente contem o caminho antigo.
    [ -d "$1" ] || return 0
    grep -rlZ --binary-files=text 'com\.termux' "$1" 2>/dev/null | \
        xargs -0 -r sed -i 's/com\.termux/com.ackapp/g' 2>/dev/null
    # Links simbolicos com caminho absoluto antigo
    find "$1" -type l 2>/dev/null | while IFS= read -r link; do
        target="$(readlink "$link")"
        case "$target" in
            *com.termux*)
                new="$(printf '%s' "$target" | sed 's/com\.termux/com.ackapp/g')"
                ln -sf "$new" "$link"
                ;;
        esac
    done
    return 0
}

register_status() {
    # register_status <nome> <arquivo-control>
    # Substitui a entrada do pacote no status pela do .deb instalado
    # (versao exata, com epoch). Nunca manter a entrada antiga: era
    # isso que quebrava as dependencias nas instalacoes seguintes.
    name="$1"; control="$2"
    [ -f "$control" ] || return 0
    mkdir -p "$(dirname "$STATUS")"
    [ -f "$STATUS" ] || touch "$STATUS"
    [ -f "$STATUS.ack-bak" ] || cp "$STATUS" "$STATUS.ack-bak" 2>/dev/null
    stanza="$TMP/stanza-$name"
    # Monta a entrada nova: control corrigido + Status logo apos Package
    sed 's/com\.termux/com.ackapp/g' "$control" | awk '
        /^Package:/ && !done { print; print "Status: install ok installed"; done=1; next }
        /^Status:/ { next }
        { print }
        END { if (!done) print "Status: install ok installed" }
    ' > "$stanza"
    # Remove a entrada antiga do pacote (paragrafos separados por linha
    # em branco; descricao usa " ." nas linhas vazias, entao e seguro)
    awk -v pkg="$name" '
        BEGIN { RS=""; ORS="\n\n" }
        {
            n = split($0, lines, "\n")
            found = 0
            for (i = 1; i <= n; i++)
                if (lines[i] == "Package: " pkg) found = 1
            if (!found) print
        }
    ' "$STATUS" > "$STATUS.tmp" && mv "$STATUS.tmp" "$STATUS"
    cat "$stanza" >> "$STATUS"
    printf '\n' >> "$STATUS"
    rm -f "$stanza"
}

# Lista de pacotes desta rodada (nome|stage), pra segunda passada
ROUND_LIST="$TMP/round-list"

install_tree() {
    # install_tree <origem> <destino>: copia a arvore arquivo a
    # arquivo de forma atomica: cada arquivo e copiado pra um
    # temporario NA MESMA pasta do destino e depois renomeado por
    # cima (rename). Isso resolve os tres erros do pkg upgrade na
    # v0.9 de uma vez:
    # - executavel em uso (bin/bash, bin/dash): rename nao precisa
    #   escrever no arquivo rodando ("Text file busy"); o processo
    #   aberto continua no arquivo antigo, o novo vale pra proxima
    #   abertura.
    # - arquivo somente-leitura (libexec/termux-am/am.apk): rename
    #   so precisa da pasta gravavel, nao do arquivo.
    # - biblioteca pela metade: nenhum comando enxerga arquivo
    #   parcial, entao nada de "Segmentation fault" no meio da
    #   atualizacao.
    # Retorna 1 se algum arquivo falhar (os que ja foram trocados
    # estao inteiros; o pacote nao e registrado e a proxima
    # rodada tenta de novo).
    tree_src="$1"
    tree_dst="$2"
    tree_fail=0
    mkdir -p "$tree_dst" || return 1
    chmod u+w "$tree_dst" 2>/dev/null
    dir_list="$TMP/tree-dirs-$$"
    file_list="$TMP/tree-files-$$"
    (cd "$tree_src" && find . -type d) > "$dir_list" 2>/dev/null
    while IFS= read -r rel; do
        rel="${rel#./}"
        [ -n "$rel" ] && [ "$rel" != "." ] || continue
        dest="$tree_dst/$rel"
        # No destino tem arquivo/link onde vai pasta: tira antes.
        if [ -e "$dest" ] && [ ! -d "$dest" ]; then
            rm -f "$dest" 2>/dev/null
        fi
        mkdir -p "$dest" 2>/dev/null || tree_fail=1
        # Pasta somente-leitura impediria o temporario: libera.
        chmod u+w "$dest" 2>/dev/null
    done < "$dir_list"
    (cd "$tree_src" && find . \( -type f -o -type l \)) \
        > "$file_list" 2>/dev/null
    while IFS= read -r rel; do
        rel="${rel#./}"
        [ -n "$rel" ] || continue
        dest="$tree_dst/$rel"
        dest_dir="$(dirname "$dest")"
        mkdir -p "$dest_dir" 2>/dev/null
        chmod u+w "$dest_dir" 2>/dev/null
        # No destino tem pasta onde vai arquivo: so remove dentro
        # do prefixo, nunca fora dele.
        if [ -d "$dest" ] && [ ! -L "$dest" ]; then
            case "$dest" in
                "$PREFIX"/*) rm -rf "$dest" 2>/dev/null ;;
            esac
        fi
        tmp_dest="$dest_dir/.ack-novo-$$"
        rm -f "$tmp_dest" 2>/dev/null
        if ! cp -a "$tree_src/$rel" "$tmp_dest" 2>/dev/null; then
            rm -f "$tmp_dest" 2>/dev/null
            warn "nao copiou $rel"
            tree_fail=1
            continue
        fi
        if ! mv -f "$tmp_dest" "$dest" 2>/dev/null; then
            # Ultimo recurso: libera e remove o destino, tenta de
            # novo. Arquivo em uso pode ser removido (o processo
            # continua com ele aberto); so nao pode ser escrito.
            chmod u+w "$dest" 2>/dev/null
            rm -f "$dest" 2>/dev/null
            if ! mv -f "$tmp_dest" "$dest" 2>/dev/null; then
                rm -f "$tmp_dest" 2>/dev/null
                warn "nao instalou $rel"
                tree_fail=1
                continue
            fi
        fi
    done < "$file_list"
    rm -f "$dir_list" "$file_list"
    return "$tree_fail"
}

unpack_deb() {
    deb="$1"
    name="$(dpkg-deb -f "$deb" Package 2>/dev/null)"
    version="$(dpkg-deb -f "$deb" Version 2>/dev/null)"
    if [ -z "$name" ]; then
        name="$(basename "$deb" | cut -d_ -f1)"
    fi
    stage="$TMP/$name"
    rm -rf "$stage"
    mkdir -p "$stage/data" "$stage/control"
    if ! dpkg-deb -x "$deb" "$stage/data" 2>/dev/null || \
       [ -z "$(find "$stage/data" -type f 2>/dev/null | head -1)" ]; then
        # Extracao vazia ou falhou: tenta pelo tar de arquivos do
        # .deb antes de desistir (diagnostico das v0.5/v0.6 no
        # aparelho: a arvore de pastas existia, mas sem arquivo).
        rm -rf "$stage/data"
        mkdir -p "$stage/data"
        if ! dpkg-deb --fsys-tarfile "$deb" 2>/dev/null | \
             tar -xf - -C "$stage/data" 2>/dev/null; then
            err "falha ao extrair $name"
            return 1
        fi
    fi
    dpkg-deb -e "$deb" "$stage/control" 2>/dev/null
    # Pacote vazio/meta (so dependencias, nenhum arquivo de verdade,
    # ex.: vulkan-icd): registra como instalado e pronto. Erro aqui
    # deixava a dependencia quebrada pra sempre e travava o pkg
    # inteiro (v0.8 no aparelho). A lista do proprio .deb decide:
    # se nao ha arquivo regular nem link, e meta de verdade, nao
    # falha de extracao.
    file_count="$(dpkg-deb -c "$deb" 2>/dev/null | grep -c '^-\|^l')"
    file_count="$(printf '%s' "$file_count" | tr -d ' ')"
    if [ "${file_count:-0}" -eq 0 ] 2>/dev/null; then
        info_dir="$PREFIX/var/lib/dpkg/info"
        mkdir -p "$info_dir"
        : > "$info_dir/$name.list"
        register_status "$name" "$stage/control/control"
        printf '%s|%s\n' "$name" "$stage" >> "$ROUND_LIST"
        log "instalado: $name $version (pacote vazio, so dependencias)"
        return 0
    fi
    # preinst (corrigido), se existir: alguns pacotes precisam dele
    if [ -f "$stage/control/preinst" ]; then
        sed -i 's/com\.termux/com.ackapp/g' "$stage/control/preinst"
        chmod +x "$stage/control/preinst"
        DPKG_MAINTSCRIPT_PACKAGE="$name" PREFIX="$PREFIX" HOME="$HOME" \
            "$stage/control/preinst" install >/dev/null 2>&1 || \
            log "aviso: preinst de $name retornou erro (seguindo)"
    fi
    # Detecta a raiz real dos arquivos no .deb extraido testando
    # direto com [ -d ... ], comecando pelo caminho REAL confirmado
    # no aparelho: $stage/data/data/data/com.termux/files/usr
    # (TRES "data": o stage/data nosso + o ./data/data/com.termux
    # do .deb). A v0.5 procurava com find -path e o find do
    # bootstrap nao casou, mesmo com o caminho existindo na
    # listagem do erro. [ -d ] e construcao basica do sh: nao
    # depende de find nenhum.
    src=""
    for cand in \
        "$stage/data/data/data/com.termux/files/usr" \
        "$stage/data/data/com.termux/files/usr" \
        "$stage/data/com.termux/files/usr" \
        "$stage/data/data/data/com.ackapp/files/usr" \
        "$stage/data/data/com.ackapp/files/usr" \
        "$stage/data/com.ackapp/files/usr" \
        "$stage/data/usr"
    do
        if [ -d "$cand" ]; then
            src="$cand"
            break
        fi
    done
    if [ -z "$src" ] && { [ -d "$stage/data/bin" ] || [ -d "$stage/data/lib" ]; }; then
        src="$stage/data"
    fi
    # Ultimo recurso: find SEM -path (so -name, que e basico),
    # conferindo o diretorio pai com case do proprio sh.
    if [ -z "$src" ]; then
        for cand in $(find "$stage/data" -type d -name usr 2>/dev/null); do
            case "$cand" in
                */com.termux/files/usr|*/com.ackapp/files/usr)
                    src="$cand"
                    break
                    ;;
            esac
        done
    fi
    # Raiz achada mas vazia nao vale. Teste com glob do sh, sem
    # find -mindepth: se nao ha nada dentro, o glob nao expande.
    if [ -n "$src" ]; then
        nonempty=""
        for entry in "$src"/* "$src"/.[!.]*; do
            if [ -e "$entry" ] || [ -L "$entry" ]; then
                nonempty=1
                break
            fi
        done
        [ -n "$nonempty" ] || src=""
    fi
    if [ -z "$src" ]; then
        err "nao achei os arquivos de $name no .deb extraido (script v$ACK_VERSION):"
        printf 'arquivos extraidos: %s\n' \
            "$(find "$stage/data" -type f 2>/dev/null | wc -l)" >&2
        find "$stage/data" -maxdepth 8 2>/dev/null | head -30 >&2
        return 1
    fi
    total="$(find "$src" \( -type f -o -type l \) 2>/dev/null | wc -l)"
    total="$(printf '%s' "$total" | tr -d ' ')"
    if [ "$total" -eq 0 ] 2>/dev/null; then
        err "pacote $name sem nenhum arquivo pra copiar em $src"
        return 1
    fi
    fix_paths "$src"
    # Copia atomica arquivo a arquivo (temporario + rename, ver
    # install_tree): nao quebra em executavel em uso nem em
    # arquivo somente-leitura e nunca deixa arquivo pela metade.
    mkdir -p "$PREFIX"
    if ! install_tree "$src" "$PREFIX"; then
        if is_base_pkg "$name"; then
            warn "mantive a versao atual de $name (pacote da base em uso); feche e abra o AckApp e rode pkg upgrade de novo"
        else
            err "falha ao copiar $total arquivos de $name pra $PREFIX"
        fi
        return 1
    fi
    # Confere que arquivo de verdade chegou no destino: pega o
    # primeiro arquivo regular da origem e exige ele no prefixo.
    sample="$(find "$src" -type f 2>/dev/null | head -1)"
    rel="${sample#$src/}"
    if [ -z "$rel" ] || [ ! -e "$PREFIX/$rel" ]; then
        if is_base_pkg "$name"; then
            warn "mantive a versao atual de $name (pacote da base em uso); feche e abra o AckApp e rode pkg upgrade de novo"
        else
            err "copia de $name nao chegou em $PREFIX (faltou $rel)"
        fi
        return 1
    fi
    log "copiados $total arquivos de $name pra $PREFIX"
    # Registra a lista de arquivos (formato dpkg) pra pkg remove
    # saber o que apagar depois, e guarda prerm/postrm se houver.
    info_dir="$PREFIX/var/lib/dpkg/info"
    mkdir -p "$info_dir"
    (cd "$src" && find . \( -type f -o -type l \) 2>/dev/null | \
        sed "s|^\.|$PREFIX|") > "$info_dir/$name.list"
    for script in prerm postrm; do
        if [ -f "$stage/control/$script" ]; then
            sed 's/com\.termux/com.ackapp/g' \
                "$stage/control/$script" > "$info_dir/$name.$script"
            chmod +x "$info_dir/$name.$script"
        fi
    done
    # So registra no status DEPOIS de copiar e conferir.
    register_status "$name" "$stage/control/control"
    printf '%s|%s\n' "$name" "$stage" >> "$ROUND_LIST"
    log "instalado: $name $version"
    return 0
}

configure_round() {
    # Segunda passada: postinsts com todos os arquivos ja no lugar
    # (postinst de um pacote pode depender de outro da mesma rodada).
    [ -f "$ROUND_LIST" ] || return 0
    while IFS='|' read -r name stage; do
        [ -n "$name" ] || continue
        if [ -f "$stage/control/postinst" ]; then
            sed -i 's/com\.termux/com.ackapp/g' "$stage/control/postinst"
            chmod +x "$stage/control/postinst"
            DPKG_MAINTSCRIPT_PACKAGE="$name" PREFIX="$PREFIX" HOME="$HOME" \
                "$stage/control/postinst" configure >/dev/null 2>&1 || \
                log "aviso: postinst de $name retornou erro (seguindo)"
        fi
        rm -rf "$stage"
    done < "$ROUND_LIST"
    rm -f "$ROUND_LIST"
    hash -r 2>/dev/null
    return 0
}

install_downloaded() {
    # Instala todos os .deb que estiverem no cache. Retorna 1 se algum
    # falhar, mas tenta todos.
    fail=0
    found=0
    rm -f "$ROUND_LIST"
    for deb in "$CACHE"/*.deb; do
        [ -e "$deb" ] || continue
        found=1
        if ! unpack_deb "$deb"; then
            deb_name="$(basename "$deb" | cut -d_ -f1)"
            # Pacote da base em uso que nao atualizou vira aviso
            # (ja explicado no unpack_deb), nao erro do upgrade
            # inteiro: a versao atual continua funcionando e a
            # proxima rodada tenta de novo.
            if is_base_pkg "$deb_name"; then
                warn "$deb_name ficou na versao atual por enquanto (sem problema pra usar)"
            else
                fail=1
            fi
        fi
        rm -f "$deb"
    done
    configure_round
    [ "$found" -eq 0 ] && return 2
    return "$fail"
}

download_only() {
    # download_only <args do apt-get install...>
    rm -f "$CACHE"/*.deb
    apt-get install -y --download-only --no-install-recommends \
        -o Dir::Cache::archives="$CACHE" "$@"
}

download_forced() {
    # Ultimo recurso: apt-get download baixa o .deb mesmo se o status
    # disser que ja esta instalado (caso de quem rodou v0.2/v0.3 e
    # ficou com status dizendo instalado sem os arquivos existirem).
    # So baixa os pacotes pedidos, sem dependencias: elas ja foram
    # registradas nas rodadas anteriores e serao reinstaladas pelas
    # suas proprias etapas.
    rm -f "$CACHE"/*.deb
    (cd "$CACHE" && apt-get download "$@")
}


missing_deps() {
    # Nomes das dependencias que o apt diz faltar agora, um por linha.
    apt-get check 2>&1 | \
        sed -n 's/.*Depends: \([^ ]*\).*/\1/p' | sort -u
}

download_named() {
    # Baixa .deb pelo nome, sem resolver nada: funciona mesmo com
    # dependencia quebrada no status (apt-get download nao confere
    # o estado instalado). E a rota de fuga quando o apt recusa o
    # install --download-only por unmet dependencies alheias.
    rm -f "$CACHE"/*.deb
    (cd "$CACHE" && apt-get download "$@")
}

install_named_fallback() {
    # install_named_fallback <pacote...>: baixa pelo nome (pedidos +
    # dependencias faltantes) e instala o que baixar, repetindo
    # enquanto aparecer dependencia nova faltando (max 3 rodadas).
    log "baixando direto pelo nome: $*"
    # shellcheck disable=SC2046
    if ! download_named "$@" $(missing_deps); then
        # Um nome invalido nao pode derrubar os outros: tenta um a um.
        rm -f "$CACHE"/*.deb
        for pkg_name in "$@" $(missing_deps); do
            (cd "$CACHE" && apt-get download "$pkg_name") || \
                log "aviso: nao baixou $pkg_name (seguindo)"
        done
    fi
    install_downloaded
    rc=$?
    rounds=0
    while [ "$rounds" -lt 3 ] && ! apt-get check >/dev/null 2>&1; do
        rounds=$((rounds + 1))
        missing="$(missing_deps)"
        [ -n "$missing" ] || break
        log "instalando dependencias que faltavam: $missing"
        # shellcheck disable=SC2086
        download_named $missing || break
        install_downloaded || rc=1
    done
    return "$rc"
}

ensure_libcxx() {
    # A libc++ do ambiente inicial pode ser velha pros pacotes
    # atuais: node/ffmpeg instalavam mas nao abriam (cannot locate
    # symbol __ndk113...). Se houver libc++ mais nova no
    # repositorio, instala ela antes de qualquer pacote novo.
    policy="$(apt-cache policy libc++ 2>/dev/null)"
    installed="$(printf '%s\n' "$policy" | sed -n 's/.*Installed: //p' | head -1)"
    candidate="$(printf '%s\n' "$policy" | sed -n 's/.*Candidate: //p' | head -1)"
    [ -n "$candidate" ] && [ "$candidate" != "(none)" ] || return 0
    if [ -n "$installed" ] && [ "$installed" != "(none)" ] && \
       dpkg --compare-versions "$installed" ge "$candidate" 2>/dev/null; then
        return 0
    fi
    log "atualizando a base (libc++ $installed -> $candidate)..."
    install_named_fallback libc++ || \
        log "aviso: nao consegui atualizar a libc++ (seguindo)"
    return 0
}

repair_status() {
    # Recupera instalacao com status quebrado (ex.: v0.2 registrou
    # versao velha de openssl/ncurses e o apt nao instala mais nada):
    # 1) corrige caminho antigo que tenha ficado nos arquivos ja
    #    instalados (a v0.2 nao corrigia por falta de perl);
    # 2) baixa e instala o que o apt pedir pra fechar as dependencias;
    # 3) confere com apt-get check.
    log "verificando consistencia dos pacotes..."
    for dir in bin lib libexec etc; do
        fix_paths "$PREFIX/$dir"
    done
    if apt-get check >/dev/null 2>&1; then
        log "pacotes consistentes"
        return 0
    fi
    log "dependencias quebradas detectadas, corrigindo..."
    rm -f "$CACHE"/*.deb
    if apt-get -f install -y --download-only --no-remove \
            --no-install-recommends \
            -o Dir::Cache::archives="$CACHE" || \
       apt-get dist-upgrade -y --download-only --no-remove \
            --no-install-recommends \
            -o Dir::Cache::archives="$CACHE"; then
        install_downloaded
    fi
    if apt-get check >/dev/null 2>&1; then
        log "dependencias corrigidas"
        return 0
    fi
    # Rota de fuga: baixa pelo nome o que falta (pacote vazio/meta
    # incluso) e instala, sem depender do apt aceitar o estado atual.
    missing="$(missing_deps)"
    if [ -n "$missing" ]; then
        # shellcheck disable=SC2086
        install_named_fallback $missing
    fi
    if apt-get check >/dev/null 2>&1; then
        log "dependencias corrigidas"
        return 0
    fi
    err "ainda ha dependencias quebradas; veja o log e tente de novo"
    apt-get check 2>&1 | tail -20
    return 1
}

remove_packages() {
    # Remove pacote instalado pelo pkg: apaga os arquivos da lista
    # registrada na instalacao e tira a entrada do status. Pacote do
    # ambiente inicial (sem lista nossa) nao e removido daqui.
    fail=0
    for name in "$@"; do
        list_file="$PREFIX/var/lib/dpkg/info/$name.list"
        if [ ! -f "$list_file" ]; then
            err "$name nao foi instalado pelo pkg (sem lista de arquivos); nao removi"
            fail=1
            continue
        fi
        for script in prerm postrm; do
            hook="$PREFIX/var/lib/dpkg/info/$name.$script"
            if [ "$script" = "prerm" ] && [ -x "$hook" ]; then
                DPKG_MAINTSCRIPT_PACKAGE="$name" PREFIX="$PREFIX" \
                    HOME="$HOME" "$hook" remove >/dev/null 2>&1 || true
            fi
        done
        # Apaga so arquivos dentro do prefixo, do mais fundo pro raso.
        sort -r "$list_file" | while IFS= read -r file; do
            case "$file" in
                "$PREFIX"/*) rm -f "$file" ;;
            esac
        done
        hook="$PREFIX/var/lib/dpkg/info/$name.postrm"
        if [ -x "$hook" ]; then
            DPKG_MAINTSCRIPT_PACKAGE="$name" PREFIX="$PREFIX" \
                HOME="$HOME" "$hook" remove >/dev/null 2>&1 || true
        fi
        rm -f "$PREFIX/var/lib/dpkg/info/$name.list" \
              "$PREFIX/var/lib/dpkg/info/$name.prerm" \
              "$PREFIX/var/lib/dpkg/info/$name.postrm"
        if [ -f "$STATUS" ]; then
            awk -v pkg="$name" '
                BEGIN { RS=""; ORS="\n\n" }
                {
                    n = split($0, lines, "\n")
                    found = 0
                    for (i = 1; i <= n; i++)
                        if (lines[i] == "Package: " pkg) found = 1
                    if (!found) print
                }
            ' "$STATUS" > "$STATUS.tmp" && mv "$STATUS.tmp" "$STATUS"
        fi
        log "removido: $name"
    done
    hash -r 2>/dev/null
    return "$fail"
}

list_installed() {
    [ -f "$STATUS" ] || return 0
    awk '
        /^Package:/ { pkg = $2 }
        /^Version:/ { ver = $2 }
        /^$/ { if (pkg != "") print pkg, ver; pkg = ""; ver = "" }
        END { if (pkg != "") print pkg, ver }
    ' "$STATUS" | sort
}

ensure_pkg_link

case "$1" in
    --version|-v|version)
        echo "AckApp pkg $ACK_VERSION - by: Benny"
        ;;
    help|--help|-h|"")
        usage
        ;;
    update)
        log "atualizando lista de pacotes..."
        apt-get update
        ;;
    repair)
        repair_status
        ;;
    upgrade)
        if ! apt-get check >/dev/null 2>&1; then
            repair_status || \
                log "aviso: seguindo mesmo com dependencias quebradas"
        fi
        log "procurando atualizacoes..."
        rm -f "$CACHE"/*.deb
        if apt-get upgrade -y --download-only --no-install-recommends \
                -o Dir::Cache::archives="$CACHE"; then
            install_downloaded
            rc=$?
            if [ "$rc" -eq 2 ]; then
                log "tudo atualizado"
            elif [ "$rc" -ne 0 ]; then
                err "algum pacote falhou na atualizacao"
                exit 1
            else
                log "atualizacao pronta"
                log "feche e abra o AckApp pra usar a base nova"
            fi
        else
            # Dependencia quebrada nao pode travar o upgrade: baixa
            # pelo nome o que esta desatualizado + o que falta.
            log "apt recusou; atualizando direto pelo nome..."
            upgradable="$(apt list --upgradable 2>/dev/null |                 sed -n 's|^\([^/]*\)/.*|\1|p')"
            # shellcheck disable=SC2086
            if [ -n "$upgradable" ] && install_named_fallback $upgradable; then
                ensure_libcxx
                log "atualizacao pronta"
            else
                err "atualizacao falhou (rode pkg update e tente de novo)"
                exit 1
            fi
        fi
        ;;
    search)
        shift
        if [ $# -eq 0 ]; then err "uso: pkg search <texto>"; exit 1; fi
        apt-cache search "$@"
        ;;
    show)
        shift
        if [ $# -eq 0 ]; then err "uso: pkg show <pacote>"; exit 1; fi
        apt-cache show "$@"
        ;;
    list-installed|list)
        if [ "$2" = "all" ]; then
            apt-cache pkgnames | sort
        else
            list_installed
        fi
        ;;
    remove|uninstall)
        shift
        # Aceita -y, sem perguntar nada.
        pkgs=""
        for arg in "$@"; do
            case "$arg" in -y|--yes) ;; *) pkgs="$pkgs $arg" ;; esac
        done
        if [ -z "$pkgs" ]; then err "uso: pkg remove <pacote>..."; exit 1; fi
        # shellcheck disable=SC2086
        remove_packages $pkgs || exit 1
        ;;
    clean)
        rm -f "$CACHE"/*.deb
        apt-get clean 2>/dev/null
        log "cache limpo"
        ;;
    install)
        shift
        # Aceita -y, sem perguntar nada.
        pkgs=""
        for arg in "$@"; do
            case "$arg" in -y|--yes) ;; *) pkgs="$pkgs $arg" ;; esac
        done
        if [ -z "$pkgs" ]; then err "uso: pkg install <pacote>..."; exit 1; fi
        # shellcheck disable=SC2086
        set -- $pkgs
        # Status quebrado trava qualquer instalacao: corrige antes.
        if ! apt-get check >/dev/null 2>&1; then
            repair_status || \
                log "aviso: seguindo mesmo com dependencias quebradas"
        fi
        ensure_libcxx
        log "baixando: $* (prefixo $PREFIX)"
        # --reinstall garante baixar o .deb mesmo se o apt achar que ja
        # esta instalado (repara arquivos e status); se o apt recusar
        # (pacote novo), tenta do jeito normal. Se recusar por
        # dependencia quebrada alheia, baixa direto pelo nome: um
        # pacote quebrado nao pode travar a instalacao dos outros.
        if download_only --reinstall "$@" || download_only "$@"; then
            install_downloaded
            rc=$?
        else
            log "apt recusou o download; tentando direto pelo nome..."
            install_named_fallback "$@"
            rc=$?
        fi
        if [ "$rc" -eq 2 ]; then
            # Nada baixado, mas foi pedido instalar: status pode estar
            # dizendo instalado sem os arquivos existirem (v0.2/v0.3).
            # Forca o download dos .deb e instala de verdade.
            log "nada baixado; forcando download de: $*"
            if download_forced "$@"; then
                install_downloaded
                rc=$?
            fi
            if [ "$rc" -eq 2 ]; then
                err "nao consegui baixar: $*"
                exit 1
            fi
        fi
        if [ "$rc" -ne 0 ]; then
            err "algum pacote falhou; rode de novo pra tentar outra vez"
            exit 1
        fi
        log "pronto: $*"
        ;;
    *)
        err "comando nao conhecido: $1"
        usage
        exit 1
        ;;
esac
