#!/usr/bin/env python3
"""Etiqueta de título transparente no canto superior esquerdo de cada Alacritty.

Identifica repositórios madcap procurando um diretório `.mc` subindo a partir do
diretório atual (cwd) do terminal:
- Em um repositório madcap (`<repo>/.mc/id`): exibe ` <id>` em negrito (estilo
  starship git), usando a cor hex associada ao id em `PROJETOS_CORES`, sem fundo.
- Em qualquer diretório não madcap (incluindo a home após Super+c): exibe o pwd
  em cinza, sem fundo.

Uso:
  madcap-title.py              Inicia o daemon do i3 (usado via exec_always)
  madcap-title.py init [id]    Cria .mc/id e .mc/pwd no diretório atual
"""

import json
import os
import re
import signal
import socket
import struct
import subprocess
import sys
import time
from pathlib import Path

# ---------------------------------------------------------------------------
# Configuração de cores dos projetos madcap (id -> cor hex)
# ---------------------------------------------------------------------------
PROJETOS_CORES = {
    "madcap": "#c678dd",
    "dotfiles": "#61afef",
}

COR_PADRAO_MC = "#c678dd"  # fallback se o id não estiver em PROJETOS_CORES
COR_NAO_MC = "#888888"     # cinza para diretórios fora de repositórios madcap
ICONE_MC = "\ue0a0"        #  (ícone git_branch do Starship / Hack Nerd Font)

FONTE = "Hack Nerd Font Mono"
TAMANHO_FONTE = 10         # pt
MARGEM_X = 12              # alinhado ao padding.x do Alacritty
MARGEM_Y = 5               # margem no canto superior esquerdo
POLL_MS = 200              # atualização periódica (arraste de janela / cd sem OSC)

HOME_STR = str(Path.home())
PID_FILE = Path(os.environ.get("XDG_RUNTIME_DIR", "/tmp")) / "madcap-title.pid"

IPC_MAGIC = b"i3-ipc"
IPC_HEADER = struct.Struct("<6sII")
IPC_GET_WORKSPACES = 1
IPC_SUBSCRIBE = 2
IPC_GET_TREE = 4
IPC_EVENT_SHUTDOWN = 0x80000000 | 6


def inicializar_mc(repo_id=None):
    cwd = Path.cwd().resolve()
    mc_dir = cwd / ".mc"
    mc_dir.mkdir(exist_ok=True)
    if not repo_id:
        repo_id = cwd.name
    (mc_dir / "id").write_text(f"{repo_id}\n", encoding="utf-8")
    (mc_dir / "pwd").write_text(f"{cwd}\n", encoding="utf-8")
    print(f"Criado {mc_dir} (id={repo_id}, pwd={cwd})")
    if repo_id not in PROJETOS_CORES:
        print(
            f"Dica: adicione '{repo_id}': '#rrggbb' em PROJETOS_CORES em "
            f"{Path(__file__).resolve()} e reinicie o i3."
        )


def garantir_instancia_unica():
    if PID_FILE.exists():
        try:
            antigo = int(PID_FILE.read_text().strip())
        except (OSError, ValueError):
            antigo = None
        if antigo and antigo != os.getpid():
            try:
                cmdline = Path(f"/proc/{antigo}/cmdline").read_bytes()
                if b"madcap-title.py" in cmdline:
                    os.kill(antigo, signal.SIGTERM)
                    limite = time.monotonic() + 1.0
                    while time.monotonic() < limite:
                        if not Path(f"/proc/{antigo}").exists():
                            break
                        time.sleep(0.02)
            except OSError:
                pass
    try:
        PID_FILE.write_text(f"{os.getpid()}\n", encoding="utf-8")
    except OSError:
        pass


def limpar_pid():
    try:
        if PID_FILE.exists() and PID_FILE.read_text().strip() == str(os.getpid()):
            PID_FILE.unlink()
    except OSError:
        pass


def caminho_socket_i3():
    sock = os.environ.get("I3SOCK")
    if sock and os.path.exists(sock):
        return sock
    out = subprocess.run(
        ["i3", "--get-socketpath"],
        capture_output=True,
        text=True,
        check=True,
    ).stdout.strip()
    return out


class I3IPC:
    """Cliente minimalista para o protocolo IPC do i3 sem dependências externas."""

    def __init__(self, socket_path):
        self.socket_path = socket_path
        self.cmd_sock = self._conectar()
        self.sub_sock = self._conectar()
        self._buf = bytearray()

    def _conectar(self):
        s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        s.connect(self.socket_path)
        return s

    @staticmethod
    def _empacotar(msg_type, payload=""):
        dados = payload.encode("utf-8")
        return IPC_HEADER.pack(IPC_MAGIC, len(dados), msg_type) + dados

    @staticmethod
    def _ler_exato(sock, n):
        buf = bytearray()
        while len(buf) < n:
            chunk = sock.recv(n - len(buf))
            if not chunk:
                raise EOFError("Conexão i3 IPC encerrada")
            buf.extend(chunk)
        return bytes(buf)

    def requisitar(self, msg_type, payload=""):
        self.cmd_sock.sendall(self._empacotar(msg_type, payload))
        cab = self._ler_exato(self.cmd_sock, IPC_HEADER.size)
        magic, tamanho, _ = IPC_HEADER.unpack(cab)
        if magic != IPC_MAGIC:
            raise ValueError("Cabeçalho i3 IPC inválido")
        corpo = self._ler_exato(self.cmd_sock, tamanho)
        return json.loads(corpo.decode("utf-8"))

    def inscrever(self, eventos):
        self.sub_sock.sendall(self._empacotar(IPC_SUBSCRIBE, json.dumps(eventos)))
        cab = self._ler_exato(self.sub_sock, IPC_HEADER.size)
        _, tamanho, _ = IPC_HEADER.unpack(cab)
        self._ler_exato(self.sub_sock, tamanho)
        self.sub_sock.setblocking(False)

    def ler_eventos(self):
        """Lê todos os eventos disponíveis sem bloquear. Retorna (eventos, eof)."""
        eventos = []
        eof = False
        while True:
            try:
                chunk = self.sub_sock.recv(65536)
                if not chunk:
                    eof = True
                    break
                self._buf.extend(chunk)
            except BlockingIOError:
                break
            except OSError:
                eof = True
                break

        while len(self._buf) >= IPC_HEADER.size:
            magic, tamanho, tipo = IPC_HEADER.unpack_from(self._buf, 0)
            if magic != IPC_MAGIC:
                self._buf.clear()
                break
            total = IPC_HEADER.size + tamanho
            if len(self._buf) < total:
                break
            corpo = bytes(self._buf[IPC_HEADER.size : total])
            del self._buf[:total]
            try:
                dados = json.loads(corpo.decode("utf-8"))
            except json.JSONDecodeError:
                dados = {}
            eventos.append((tipo, dados))

        return eventos, eof

    def fechar(self):
        for s in (self.cmd_sock, self.sub_sock):
            try:
                s.close()
            except OSError:
                pass


def pid_da_janela(win_id):
    try:
        saida = subprocess.run(
            ["xprop", "-id", str(win_id), "_NET_WM_PID"],
            capture_output=True,
            text=True,
            timeout=0.5,
        ).stdout
    except (OSError, subprocess.SubprocessError):
        return None
    m = re.search(r"= (\d+)", saida)
    return int(m.group(1)) if m else None


def descendentes(pid):
    fila = [pid]
    vistos = {pid}
    resultado = []
    while fila:
        atual = fila.pop(0)
        try:
            tarefas = list(Path(f"/proc/{atual}/task").iterdir())
        except OSError:
            continue
        for tarefa in tarefas:
            try:
                filhos = [int(x) for x in (tarefa / "children").read_text().split()]
            except (OSError, ValueError):
                continue
            for f in filhos:
                if f not in vistos:
                    vistos.add(f)
                    resultado.append(f)
                    fila.append(f)
    return resultado


def em_foreground(pid):
    try:
        stat = Path(f"/proc/{pid}/stat").read_text()
        campos = stat[stat.rindex(")") + 2 :].split()
        pgrp = int(campos[2])
        tpgid = int(campos[5])
        return tpgid > 0 and pgrp == tpgid
    except (OSError, ValueError, IndexError):
        return False


def cwd_do_processo(pid):
    try:
        return os.readlink(f"/proc/{pid}/cwd")
    except OSError:
        return None


def cwd_do_alacritty(alacritty_pid):
    """Retorna o diretório atual do processo em foreground (ou do shell filho)."""
    filhos = descendentes(alacritty_pid)
    if not filhos:
        return cwd_do_processo(alacritty_pid)

    # Prefere o processo em foreground mais profundo (ex.: subshell ou vim com :cd)
    for pid in reversed(filhos):
        if em_foreground(pid):
            cwd = cwd_do_processo(pid)
            if cwd:
                return cwd

    # Fallback: primeiro filho direto (geralmente o shell)
    for pid in filhos:
        cwd = cwd_do_processo(pid)
        if cwd:
            return cwd

    return cwd_do_processo(alacritty_pid)


def resolver_rotulo(cwd):
    """Retorna (texto, cor_hex, eh_madcap) a partir do diretório atual."""
    if not cwd:
        return ("~", COR_NAO_MC, False)

    atual = Path(cwd)
    for diretorio in (atual, *atual.parents):
        arquivo_id = diretorio / ".mc" / "id"
        if arquivo_id.is_file():
            try:
                repo_id = arquivo_id.read_text(encoding="utf-8").strip()
            except OSError:
                repo_id = ""
            if repo_id:
                cor = PROJETOS_CORES.get(repo_id, COR_PADRAO_MC)
                return (f"{ICONE_MC} {repo_id}", cor, True)

    if cwd == HOME_STR:
        exibir = "~"
    elif cwd.startswith(HOME_STR + "/"):
        exibir = "~" + cwd[len(HOME_STR) :]
    else:
        exibir = cwd
    return (exibir, COR_NAO_MC, False)


def retangulos_colidem(a, b):
    return (
        a[0] < b[0] + b[2]
        and a[0] + a[2] > b[0]
        and a[1] < b[1] + b[3]
        and a[1] + a[3] > b[1]
    )


def coletar_visiveis(arvore, workspaces_visiveis):
    """Retorna (alacrittys_visiveis, todos_win_ids) respeitando foco, abas e fullscreen.

    Cada item de `alacrittys_visiveis` é um dict com:
      win_id, rect, acima (lista de retângulos de janelas acima na pilha).
    """
    todos_win_ids = set()

    def catalogar_ids(no):
        w = no.get("window")
        if w:
            todos_win_ids.add(w)
        for c in no.get("nodes", []) + no.get("floating_nodes", []):
            catalogar_ids(c)

    catalogar_ids(arvore)

    def achar_fullscreen(no):
        if no.get("fullscreen_mode", 0) != 0 and no.get("window"):
            return no
        for c in no.get("nodes", []) + no.get("floating_nodes", []):
            achado = achar_fullscreen(c)
            if achado:
                return achado
        return None

    def folhas_tiling_visiveis(no):
        if no.get("window"):
            return [no]
        filhos = no.get("nodes", [])
        if not filhos:
            return []
        layout = no.get("layout")
        if layout in ("tabbed", "stacked"):
            foco = no.get("focus") or []
            if foco:
                ativo = foco[0]
                for c in filhos:
                    if c.get("id") == ativo:
                        return folhas_tiling_visiveis(c)
            return folhas_tiling_visiveis(filhos[0])
        res = []
        for c in filhos:
            res.extend(folhas_tiling_visiveis(c))
        return res

    def folhas_floating_visiveis(ws):
        flutuantes = ws.get("floating_nodes", [])
        if not flutuantes:
            return []
        ordem_foco = ws.get("focus") or []
        pos = {cid: idx for idx, cid in enumerate(ordem_foco)}
        ordenados = sorted(flutuantes, key=lambda n: pos.get(n.get("id"), 10**9))
        res = []
        for fcon in ordenados:
            res.extend(folhas_tiling_visiveis(fcon))
        return res

    # Fullscreen global (mode == 2) cobre todas as saídas
    for output in arvore.get("nodes", []):
        if output.get("name") == "__i3":
            continue
        for c in output.get("nodes", []):
            if c.get("name") != "content":
                continue
            for ws in c.get("nodes", []):
                if ws.get("name") not in workspaces_visiveis:
                    continue
                fs = achar_fullscreen(ws)
                if fs and fs.get("fullscreen_mode") == 2:
                    props = fs.get("window_properties") or {}
                    if props.get("class") == "Alacritty":
                        return (
                            [{"win_id": fs["window"], "rect": fs["rect"], "acima": []}],
                            todos_win_ids,
                        )
                    return ([], todos_win_ids)

    alacrittys = []
    for output in arvore.get("nodes", []):
        if output.get("name") == "__i3":
            continue
        for c in output.get("nodes", []):
            if c.get("name") != "content":
                continue
            for ws in c.get("nodes", []):
                if ws.get("name") not in workspaces_visiveis:
                    continue

                fs = achar_fullscreen(ws)
                if fs:
                    props = fs.get("window_properties") or {}
                    if props.get("class") == "Alacritty":
                        alacrittys.append(
                            {"win_id": fs["window"], "rect": fs["rect"], "acima": []}
                        )
                    continue

                # Pilha do topo para o fundo: flutuantes ordenados por foco, depois tiling
                pilha = folhas_floating_visiveis(ws) + folhas_tiling_visiveis(ws)
                acima = []
                for folha in pilha:
                    r = folha.get("rect") or {}
                    ret = (
                        r.get("x", 0),
                        r.get("y", 0),
                        r.get("width", 0),
                        r.get("height", 0),
                    )
                    props = folha.get("window_properties") or {}
                    if props.get("class") == "Alacritty" and folha.get("window"):
                        alacrittys.append(
                            {
                                "win_id": folha["window"],
                                "rect": r,
                                "acima": list(acima),
                            }
                        )
                    acima.append(ret)

    return alacrittys, todos_win_ids


def executar_daemon():
    import cairo
    import gi

    gi.require_version("Gdk", "3.0")
    gi.require_version("Gtk", "3.0")
    gi.require_version("Pango", "1.0")
    from gi.repository import Gdk, GLib, Gtk, Pango  # noqa: E402

    garantir_instancia_unica()

    css = Gtk.CssProvider()
    css.load_from_data(b"window { background-color: transparent; }\n")
    Gtk.StyleContext.add_provider_for_screen(
        Gdk.Screen.get_default(), css, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION
    )

    class EtiquetaJanela:
        def __init__(self):
            self.win = Gtk.Window(type=Gtk.WindowType.POPUP)
            self.win.set_title("mc-title")
            self.win.set_role("mc-title")
            self.win.set_type_hint(Gdk.WindowTypeHint.DOCK)
            self.win.set_decorated(False)
            self.win.set_accept_focus(False)
            self.win.set_focus_on_map(False)
            self.win.set_skip_taskbar_hint(True)
            self.win.set_skip_pager_hint(True)
            self.win.set_app_paintable(True)

            screen = self.win.get_screen()
            visual = screen.get_rgba_visual()
            if visual is not None and screen.is_composited():
                self.win.set_visual(visual)

            self.win.connect("draw", self._on_draw)
            self.win.connect("realize", self._on_realize)

            self.label = Gtk.Label()
            self.label.set_xalign(0.0)
            self.label.set_ellipsize(Pango.EllipsizeMode.END)
            self.label.show()
            self.win.add(self.label)

            self._ultimo_markup = None
            self._ultima_pos = None
            self._ultima_largura_max = None
            self._ultimo_tam = (80, 18)
            self._visivel = False

        @staticmethod
        def _on_draw(_widget, cr):
            cr.set_operator(cairo.OPERATOR_SOURCE)
            cr.set_source_rgba(0, 0, 0, 0)
            cr.paint()
            cr.set_operator(cairo.OPERATOR_OVER)
            return False

        @staticmethod
        def _on_realize(win):
            gdk_win = win.get_window()
            if gdk_win is not None:
                # 100% click-through: eventos de mouse passam direto para o terminal
                gdk_win.input_shape_combine_region(cairo.Region(), 0, 0)

        def medir(self, texto, eh_madcap, largura_max):
            peso = "Bold" if eh_madcap else "Regular"
            escapado = GLib.markup_escape_text(texto)
            markup = (
                f'<span font_desc="{FONTE} {peso} {TAMANHO_FONTE}">{escapado}</span>'
            )
            layout = self.label.create_pango_layout("")
            layout.set_markup(markup)
            texto_w, texto_h = layout.get_pixel_size()
            w = min(max(1, texto_w + 2), max(60, int(largura_max)))
            h = max(1, texto_h)
            return (w, h)

        def atualizar(self, texto, cor, eh_madcap, x, y, largura_max):
            peso = "Bold" if eh_madcap else "Regular"
            escapado = GLib.markup_escape_text(texto)
            markup = (
                f'<span font_desc="{FONTE} {peso} {TAMANHO_FONTE}" '
                f'foreground="{cor}">{escapado}</span>'
            )
            largura_max = max(60, int(largura_max))

            if markup != self._ultimo_markup or largura_max != self._ultima_largura_max:
                layout = self.label.create_pango_layout("")
                layout.set_markup(markup)
                texto_w, texto_h = layout.get_pixel_size()
                w = min(max(1, texto_w + 2), largura_max)
                h = max(1, texto_h)
                self.label.set_markup(markup)
                self.label.set_size_request(w, h)
                self.win.resize(w, h)
                self._ultimo_markup = markup
                self._ultima_largura_max = largura_max
                self._ultimo_tam = (w, h)

            pos = (int(x), int(y))
            if pos != self._ultima_pos:
                self.win.move(pos[0], pos[1])
                self._ultima_pos = pos

            if not self._visivel:
                self.win.show()
                self.win.move(pos[0], pos[1])
                self._visivel = True

        def esconder(self):
            if self._visivel:
                self.win.hide()
                self._visivel = False

        def destruir(self):
            self._visivel = False
            self.win.destroy()

    ipc = I3IPC(caminho_socket_i3())
    ipc.inscrever(["window", "workspace", "shutdown"])

    etiquetas = {}      # win_id -> EtiquetaJanela
    cache_pids = {}     # win_id -> alacritty_pid

    def pid_alacritty(win_id):
        pid = cache_pids.get(win_id)
        if pid and Path(f"/proc/{pid}").exists():
            return pid
        pid = pid_da_janela(win_id)
        if pid:
            cache_pids[win_id] = pid
        return pid

    def sincronizar():
        try:
            wss = ipc.requisitar(IPC_GET_WORKSPACES)
            arvore = ipc.requisitar(IPC_GET_TREE)
        except (OSError, EOFError, ValueError):
            Gtk.main_quit()
            return False

        ws_visiveis = {w["name"] for w in wss if w.get("visible")}
        visiveis, todos_ids = coletar_visiveis(arvore, ws_visiveis)
        visiveis_ids = set()

        for item in visiveis:
            win_id = item["win_id"]
            r = item["rect"]
            w_rect = r.get("width", 0)
            h_rect = r.get("height", 0)
            if w_rect < 80 or h_rect < 30:
                continue

            pid = pid_alacritty(win_id)
            cwd = cwd_do_alacritty(pid) if pid else None
            texto, cor, eh_madcap = resolver_rotulo(cwd)

            etq = etiquetas.get(win_id)
            if etq is None:
                etq = EtiquetaJanela()
                etiquetas[win_id] = etq

            lx = r.get("x", 0) + MARGEM_X
            ly = r.get("y", 0) + MARGEM_Y
            largura_max = w_rect - 2 * MARGEM_X
            est_w, est_h = etq.medir(texto, eh_madcap, largura_max)
            caixa_etq = (lx, ly, est_w, est_h)

            if any(retangulos_colidem(caixa_etq, outro) for outro in item["acima"]):
                etq.esconder()
                continue

            etq.atualizar(texto, cor, eh_madcap, lx, ly, largura_max)
            visiveis_ids.add(win_id)

        # Esconde etiquetas de janelas ocultas; destrói as que foram fechadas
        for win_id in list(etiquetas.keys()):
            if win_id not in todos_ids:
                etiquetas.pop(win_id).destruir()
                cache_pids.pop(win_id, None)
            elif win_id not in visiveis_ids:
                etiquetas[win_id].esconder()

        return True

    def ao_evento_i3(_fd, condicao):
        if condicao & (GLib.IOCondition.HUP | GLib.IOCondition.ERR):
            Gtk.main_quit()
            return False
        eventos, eof = ipc.ler_eventos()
        for tipo, _dados in eventos:
            if tipo == IPC_EVENT_SHUTDOWN:
                Gtk.main_quit()
                return False
        if eof:
            Gtk.main_quit()
            return False
        if eventos:
            sincronizar()
        return True

    def encerrar(*_args):
        Gtk.main_quit()
        return False

    GLib.unix_signal_add(GLib.PRIORITY_DEFAULT, signal.SIGTERM, encerrar)
    GLib.unix_signal_add(GLib.PRIORITY_DEFAULT, signal.SIGINT, encerrar)
    GLib.io_add_watch(
        ipc.sub_sock.fileno(),
        GLib.IOCondition.IN | GLib.IOCondition.HUP | GLib.IOCondition.ERR,
        ao_evento_i3,
    )
    GLib.timeout_add(POLL_MS, sincronizar)

    sincronizar()
    try:
        Gtk.main()
    finally:
        for etq in etiquetas.values():
            etq.destruir()
        ipc.fechar()
        limpar_pid()


def main():
    if len(sys.argv) >= 2 and sys.argv[1] == "init":
        repo_id = sys.argv[2] if len(sys.argv) >= 3 else None
        inicializar_mc(repo_id)
        return
    executar_daemon()


if __name__ == "__main__":
    main()
