#!/usr/bin/env bash
set -euo pipefail

DOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
BAK="$HOME/.dotfiles-backup-$(date +%Y%m%d-%H%M%S)"
backed_up=0
links_only=0

for arg in "$@"; do
  case "$arg" in
    --links-only) links_only=1 ;;
    -h|--help)
      echo "Uso: $0 [--links-only]"
      echo "  Sem opções: instala pacotes, fontes, Starship, vim-plug/plugins e cria todos os symlinks."
      echo "  --links-only: cria/atualiza apenas os symlinks e entradas do layout.py."
      exit 0
      ;;
    *)
      echo "Opção desconhecida: $arg" >&2
      exit 1
      ;;
  esac
done

step() { printf '\n==> %s\n' "$1"; }

link() {
  local src="$1" dst="$2" rel
  mkdir -p "$(dirname "$dst")"

  if [ -L "$dst" ] && [ "$(readlink -f "$dst")" = "$(readlink -f "$src")" ]; then
    printf 'ok      %s -> %s\n' "$dst" "$src"
    return
  fi

  if [ -e "$dst" ] && [ ! -L "$dst" ]; then
    rel="${dst#"$HOME"/}"
    mkdir -p "$BAK/$(dirname "$rel")"
    mv "$dst" "$BAK/$rel"
    backed_up=1
    printf 'backup  %s -> %s/%s\n' "$dst" "$BAK" "$rel"
  fi

  ln -sfn "$src" "$dst"
  printf 'link    %s -> %s\n' "$dst" "$src"
}

install_apt_packages() {
  if ! command -v apt-get >/dev/null 2>&1; then
    echo "apt-get não encontrado; pulei a instalação de pacotes do sistema."
    return
  fi

  local pkgs=(
    # i3 e ambiente gráfico
    i3 i3status i3lock i3blocks dex picom rofi dunst libnotify-bin alacritty
    network-manager-gnome numlockx unclutter x11-xserver-utils x11-utils
    brightnessctl pulseaudio-utils mpg123 bc thunar flameshot
    # GTK / Python (welcome.py)
    python3-gi gir1.2-gtk-3.0
    # Vim (+clipboard) e utilitários CLI
    vim-gtk3 git curl fzf fontconfig gawk make byobu
    # Fontes e temas de ícones
    fonts-noto-core fonts-dejavu-core
    breeze-icon-theme papirus-icon-theme adwaita-icon-theme
  )

  local missing=()
  for pkg in "${pkgs[@]}"; do
    if ! dpkg -s "$pkg" >/dev/null 2>&1; then
      missing+=("$pkg")
    fi
  done

  if [ "${#missing[@]}" -eq 0 ]; then
    echo "Todos os pacotes APT já estão instalados."
    return
  fi

  echo "Instalando pacotes ausentes: ${missing[*]}"
  sudo apt-get update
  sudo apt-get install -y "${missing[@]}"
}

install_flatpak_flameshot() {
  # i3/config usa `flatpak run org.flameshot.Flameshot gui` em $mod+Shift+s
  if ! command -v flatpak >/dev/null 2>&1; then
    return
  fi
  if flatpak info org.flameshot.Flameshot >/dev/null 2>&1; then
    echo "Flameshot (Flatpak) já instalado."
    return
  fi
  if flatpak remotes --columns=name 2>/dev/null | grep -qx flathub; then
    echo "Instalando org.flameshot.Flameshot via Flatpak..."
    flatpak install -y flathub org.flameshot.Flameshot || true
  else
    echo "Nota: Flathub não configurado; se \$mod+Shift+s não abrir, instale org.flameshot.Flameshot no Flatpak ou troque para 'flameshot gui' no i3/config."
  fi
}

install_hack_nerd_font() {
  if command -v fc-list >/dev/null 2>&1 && fc-list : family | grep -qi "Hack Nerd Font"; then
    echo "Hack Nerd Font já instalada."
    return
  fi

  local font_dir="$HOME/.local/share/fonts/HackNerdFont"
  mkdir -p "$font_dir"
  echo "Baixando Hack Nerd Font..."
  curl -fsSL https://github.com/ryanoasis/nerd-fonts/releases/latest/download/Hack.tar.xz \
    | tar -xJf - -C "$font_dir"
  if command -v fc-cache >/dev/null 2>&1; then
    fc-cache -fv "$HOME/.local/share/fonts"
  fi
}

install_starship() {
  if command -v starship >/dev/null 2>&1 || [ -x "$HOME/.local/bin/starship" ]; then
    echo "Starship já instalado."
    return
  fi

  mkdir -p "$HOME/.local/bin"
  echo "Instalando Starship em $HOME/.local/bin..."
  curl -fsSL https://starship.rs/install.sh | sh -s -- -y -b "$HOME/.local/bin"
}

install_blesh() {
  if [ -r "$HOME/.local/share/blesh/ble.sh" ]; then
    echo "ble.sh já instalado."
    return
  fi

  local tmp_dir
  tmp_dir="$(mktemp -d)"
  echo "Instalando ble.sh em $HOME/.local/share/blesh..."
  git clone --recursive --depth 1 --shallow-submodules \
    https://github.com/akinomyoga/ble.sh.git "$tmp_dir/ble.sh"
  make -C "$tmp_dir/ble.sh" install PREFIX="$HOME/.local"
  rm -rf "$tmp_dir"
}

install_byobu_plugins() {
  local plugins_dir="$HOME/.tmux/plugins"
  mkdir -p "$plugins_dir"

  local repos=(
    tmux-plugins/tpm
    nhdaly/tmux-better-mouse-mode
    tmux-plugins/tmux-pain-control
    tmux-plugins/tmux-yank
  )

  local repo name dest
  for repo in "${repos[@]}"; do
    name="${repo#*/}"
    dest="$plugins_dir/$name"
    if [ -d "$dest/.git" ]; then
      echo "$name já instalado."
    else
      echo "Instalando $repo em $dest..."
      git clone --depth 1 "https://github.com/$repo.git" "$dest"
    fi
  done
}

install_links() {
  # Home
  link "$DOT/bashrc/.bashrc"      "$HOME/.bashrc"
  link "$DOT/bashrc/ssh-byobu.sh" "$HOME/.local/bin/ssh-byobu"
  link "$DOT/vimrc/.vimrc"        "$HOME/.vimrc"

  # ~/.config
  for dir in alacritty blesh dunst gtk-3.0 gtk-4.0 i3 i3blocks i3status picom rofi; do
    link "$DOT/$dir" "$HOME/.config/$dir"
  done
  link "$DOT/starship/starship.toml" "$HOME/.config/starship.toml"
  link "$DOT/byobu/.tmux.conf"       "$HOME/.config/byobu/.tmux.conf"

  # Overrides de .desktop (rofi)
  for desktop in "$DOT"/applications/*.desktop; do
    [ -e "$desktop" ] || continue
    link "$desktop" "$HOME/.local/share/applications/$(basename "$desktop")"
  done

  # Tema de cursor Circle
  link "$DOT/cursors/Circle"  "$HOME/.icons/Circle"
  link "$DOT/cursors/default" "$HOME/.icons/default"

  # Entradas .desktop do gerenciador de layouts do i3
  if command -v python3 >/dev/null 2>&1; then
    python3 "$DOT/i3/scripts/layout.py" install
    echo "Entradas .desktop do i3 layout instaladas em ~/.local/share/applications."
  fi
}

install_vim_plugins() {
  local plug_vim="$HOME/.vim/autoload/plug.vim"
  if [ ! -f "$plug_vim" ]; then
    echo "Baixando vim-plug..."
    curl -fsSLo "$plug_vim" --create-dirs \
      https://raw.githubusercontent.com/junegunn/vim-plug/master/plug.vim
  else
    echo "vim-plug já instalado."
  fi

  if command -v vim >/dev/null 2>&1; then
    echo "Instalando plugins do Vim..."
    vim --not-a-term +'set nospell' +'PlugInstall --sync' +qa </dev/null || true
  fi
}

configure_desktop_defaults() {
  # GTK4 com libadwaita lê o esquema escuro via gsettings
  if command -v gsettings >/dev/null 2>&1; then
    gsettings set org.gnome.desktop.interface color-scheme 'prefer-dark' 2>/dev/null || true
    gsettings set org.gnome.desktop.interface icon-theme 'breeze-dark' 2>/dev/null || true
    gsettings set org.gnome.desktop.interface cursor-theme 'Circle' 2>/dev/null || true
  fi

  # brightnessctl sem sudo costuma exigir o usuário no grupo video
  if getent group video >/dev/null 2>&1 && ! id -nG "$USER" | grep -qw video; then
    echo "Adicionando $USER ao grupo 'video' (para brightnessctl sem sudo)..."
    sudo usermod -aG video "$USER" || true
  fi
}

if [ "$links_only" -eq 0 ]; then
  step "Pacotes APT"
  install_apt_packages

  step "Flameshot (Flatpak)"
  install_flatpak_flameshot

  step "Fonte Hack Nerd Font"
  install_hack_nerd_font

  step "Starship prompt"
  install_starship

  step "ble.sh (histórico fantasma)"
  install_blesh

  step "Plugins do Byobu (TPM + navegação Vim)"
  install_byobu_plugins
fi

step "Symlinks e entradas do i3 layout"
install_links

if [ "$links_only" -eq 0 ]; then
  step "vim-plug e plugins do Vim"
  install_vim_plugins

  step "Ajustes de desktop (gsettings / grupo video)"
  configure_desktop_defaults
fi

echo
echo "Instalação concluída!"
if [ "$backed_up" -eq 1 ]; then
  echo "Backup dos arquivos anteriores salvo em: $BAK"
fi
echo "Próximos passos:"
echo "  1. Recarregue o shell: source ~/.bashrc"
echo "  2. No i3, reinicie com \$mod+Shift+r (ou: i3-msg restart)"
echo "  3. Se o grupo 'video' foi adicionado agora, faça logout/login para o brilho funcionar sem sudo"
