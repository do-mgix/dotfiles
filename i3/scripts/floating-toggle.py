#!/usr/bin/env python3
"""Alterna floating/tiling (Super+z) e reancora o conteúdo do Alacritty no rodapé.

Quando a janela focada é um Alacritty com bash interativo em foreground (e com
o handler _anchor_bottom do .bashrc registrado em SIGURG), espera o PTY
redimensionar após o `floating toggle` e aciona o bash para empurrar o conteúdo
visível e o prompt de volta para o rodapé sem limpar a tela.
"""

import fcntl
import json
import os
import re
import signal
import struct
import subprocess
import termios
import time
from pathlib import Path

SIGURG_BIT = 1 << (signal.SIGURG - 1)
ESPERA_RESIZE = 0.35  # segundos esperando o PTY refletir o novo tamanho
ATRASO_POS_RESIZE = 0.04  # respiro para o Alacritty/readline assentarem
TAMANHO_FLUTUANTE = "55 ppt 55 ppt"


def i3(*args):
    return subprocess.run(["i3-msg", *args], capture_output=True, text=True).stdout


def janela_focada():
    def achar(no):
        if no.get("focused"):
            return no
        for filho in no.get("nodes", []) + no.get("floating_nodes", []):
            achado = achar(filho)
            if achado:
                return achado
        return None

    try:
        arvore = json.loads(i3("-t", "get_tree"))
    except (json.JSONDecodeError, OSError):
        return None
    return achar(arvore)


def pid_da_janela(janela):
    saida = subprocess.run(
        ["xprop", "-id", str(janela), "_NET_WM_PID"],
        capture_output=True,
        text=True,
    ).stdout
    m = re.search(r"= (\d+)", saida)
    return int(m.group(1)) if m else None


def descendentes(pid):
    fila = [pid]
    vistos = {pid}
    resultado = []
    while fila:
        atual = fila.pop(0)
        for tarefa in Path(f"/proc/{atual}/task").glob("*"):
            try:
                filhos = [int(x) for x in (tarefa / "children").read_text().split()]
            except OSError:
                continue
            for f in filhos:
                if f not in vistos:
                    vistos.add(f)
                    resultado.append(f)
                    fila.append(f)
    return resultado


def bash_elegivel(pid):
    """Retorna True se pid é um bash em foreground que captura SIGURG."""
    try:
        comm = Path(f"/proc/{pid}/comm").read_text().strip()
        if comm != "bash":
            return False

        stat = Path(f"/proc/{pid}/stat").read_text()
        campos = stat[stat.rindex(")") + 2 :].split()
        pgrp = int(campos[2])
        tpgid = int(campos[5])
        if tpgid <= 0 or pgrp != tpgid:
            return False

        for linha in Path(f"/proc/{pid}/status").read_text().splitlines():
            if linha.startswith("SigCgt:"):
                mascara = int(linha.split()[1], 16)
                return bool(mascara & SIGURG_BIT)
    except (OSError, ValueError, IndexError):
        return False
    return False


def pty_do_processo(pid):
    for fd in ("0", "1", "2"):
        try:
            caminho = os.readlink(f"/proc/{pid}/fd/{fd}")
        except OSError:
            continue
        if caminho.startswith("/dev/pts/"):
            return caminho
    return None


def tamanho_pty(caminho):
    try:
        fd = os.open(caminho, os.O_RDONLY | os.O_NOCTTY)
    except OSError:
        return None
    try:
        dados = fcntl.ioctl(fd, termios.TIOCGWINSZ, b"\x00" * 8)
        rows, cols, _, _ = struct.unpack("HHHH", dados)
        return (rows, cols)
    except OSError:
        return None
    finally:
        os.close(fd)


def candidatos_alacritty(win_id):
    pid = pid_da_janela(win_id)
    if not pid:
        return []
    candidatos = []
    for desc in descendentes(pid):
        if not bash_elegivel(desc):
            continue
        pty = pty_do_processo(desc)
        if not pty:
            continue
        tam = tamanho_pty(pty)
        if tam:
            candidatos.append((desc, pty, tam))
    return candidatos


def main():
    no = janela_focada()
    candidatos = []
    if no:
        props = no.get("window_properties") or {}
        if props.get("class") == "Alacritty" and no.get("window"):
            candidatos = candidatos_alacritty(no["window"])

    if no is None:
        i3("floating toggle")
    elif str(no.get("floating", "")).endswith("_on"):
        i3("floating disable")
    else:
        i3(f"floating enable, resize set {TAMANHO_FLUTUANTE}, move position center")

    if not candidatos:
        return

    alvo = None
    limite = time.monotonic() + ESPERA_RESIZE
    while time.monotonic() < limite:
        for pid, pty, tam_antes in candidatos:
            tam_agora = tamanho_pty(pty)
            if tam_agora and tam_agora != tam_antes:
                alvo = pid
                break
        if alvo is not None:
            break
        time.sleep(0.01)

    if alvo is None and len(candidatos) == 1:
        alvo = candidatos[0][0]

    if alvo is None:
        return

    time.sleep(ATRASO_POS_RESIZE)
    if bash_elegivel(alvo):
        try:
            os.kill(alvo, signal.SIGURG)
            os.kill(alvo, signal.SIGWINCH)
        except OSError:
            pass


if __name__ == "__main__":
    main()
