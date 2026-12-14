#!/usr/bin/env python3
"""Volta o diretório padrão do terminal (e o Alacritty focado) para a home (Super+c).

Sempre grava $HOME no arquivo de estado do último diretório (para que o próximo
terminal aberto inicie na home). Se a janela focada for um Alacritty com bash
interativo em foreground (e com o handler _go_home do .bashrc registrado em
SIGUSR1), também muda o diretório da sessão atual para $HOME e redesenha o prompt.
"""

import json
import os
import re
import signal
import subprocess
import time
from pathlib import Path

HOME = Path.home()
HOME_REAL = os.path.realpath(str(HOME))
STATE_DIR = Path(os.environ.get("XDG_STATE_HOME", HOME / ".local/state"))
LAST_DIR_FILE = STATE_DIR / "last_dir"

SIGUSR1_BIT = 1 << (signal.SIGUSR1 - 1)
ESPERA_CD = 0.35


def salvar_home():
    STATE_DIR.mkdir(parents=True, exist_ok=True)
    tmp = STATE_DIR / f"last_dir.tmp.{os.getpid()}"
    tmp.write_text(f"{HOME}\n")
    os.replace(tmp, LAST_DIR_FILE)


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
    """Retorna True se pid é um bash em foreground que captura SIGUSR1."""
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
                return bool(mascara & SIGUSR1_BIT)
    except (OSError, ValueError, IndexError):
        return False
    return False


def cwd_do_processo(pid):
    try:
        return os.path.realpath(os.readlink(f"/proc/{pid}/cwd"))
    except OSError:
        return None


def main():
    salvar_home()

    no = janela_focada()
    if not no:
        return
    props = no.get("window_properties") or {}
    if props.get("class") != "Alacritty" or not no.get("window"):
        return

    pid = pid_da_janela(no["window"])
    if not pid:
        return

    alvos = [d for d in descendentes(pid) if bash_elegivel(d)]
    if not alvos:
        return

    alvo = alvos[0]
    if cwd_do_processo(alvo) == HOME_REAL:
        return

    try:
        os.kill(alvo, signal.SIGUSR1)
        os.kill(alvo, signal.SIGWINCH)
    except OSError:
        return

    limite = time.monotonic() + ESPERA_CD
    while time.monotonic() < limite:
        if cwd_do_processo(alvo) == HOME_REAL:
            break
        time.sleep(0.005)

    time.sleep(0.03)
    if bash_elegivel(alvo):
        try:
            os.kill(alvo, signal.SIGINT)
        except OSError:
            pass


if __name__ == "__main__":
    main()
