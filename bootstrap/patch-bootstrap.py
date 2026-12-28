#!/usr/bin/env python3
"""Adapta o bootstrap oficial para o AckApp.

Mesmo truque do WispMux: "com.ackapp" tem o mesmo tamanho de
"com.termux" (10 caracteres), entao trocar o caminho gravado dentro
de qualquer arquivo (inclusive binarios ELF) nao desloca nenhum byte
e nada quebra. E isso que permite o ambiente rodar dentro do AckApp
(applicationId com.ackapp) coexistindo com outros terminais.

Tambem injeta os scripts pkg/ack-setup/ack-pkg/ackapp-setup-storage
e o banner de abertura no bash.bashrc.
"""
import os
import sys
import zipfile

OLD = b"com.termux"
NEW = b"com.ackapp"
assert len(OLD) == len(NEW)

HOOK = b"""
# AckApp: banner na abertura (nada instala sozinho)
if [ ! -f "$HOME/.ackapp-setup-done" ]; then
    ack-setup --quiet
fi
if [ -z "$ACKAPP_BANNER" ]; then
    export ACKAPP_BANNER=1
    ack-setup --banner
fi
"""

MOTD = """AckApp - terminal do bot
by: Benny

Instale o que precisar, do seu jeito:
  pkg update
  pkg install nodejs python ffmpeg git
  pkg install yt-dlp
Acesso aos arquivos: ackapp-setup-storage
Atalho do bot: ackerman
"""


def main():
    src, dst, scripts_dir = sys.argv[1], sys.argv[2], sys.argv[3]
    patched = 0
    with zipfile.ZipFile(src) as zin, zipfile.ZipFile(
        dst, "w", zipfile.ZIP_DEFLATED, compresslevel=9
    ) as zout:
        names = set(zin.namelist())
        for item in zin.infolist():
            data = zin.read(item.filename)
            if OLD in data:
                data = data.replace(OLD, NEW)
                patched += 1
            if item.filename == "etc/bash.bashrc":
                data = data + HOOK
            if item.filename == "etc/motd":
                data = MOTD.encode()
            info = zipfile.ZipInfo(item.filename, date_time=item.date_time)
            info.external_attr = item.external_attr
            info.compress_type = zipfile.ZIP_DEFLATED
            zout.writestr(info, data)
        for name in ("ack-setup", "ack-pkg", "pkg",
                     "ackapp-setup-storage"):
            with open(os.path.join(scripts_dir, name + ".sh"), "rb") as fh:
                data = fh.read()
            info = zipfile.ZipInfo("bin/" + name)
            info.external_attr = 0o100755 << 16
            info.compress_type = zipfile.ZIP_DEFLATED
            zout.writestr(info, data)
        if "etc/bash.bashrc" not in names:
            info = zipfile.ZipInfo("etc/bash.bashrc")
            info.external_attr = 0o100644 << 16
            zout.writestr(info, HOOK)
        if "etc/motd" not in names:
            info = zipfile.ZipInfo("etc/motd")
            info.external_attr = 0o100644 << 16
            zout.writestr(info, MOTD.encode())
    print(f"bootstrap adaptado: {patched} arquivos com caminho corrigido")


if __name__ == "__main__":
    main()
