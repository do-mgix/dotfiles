# ~/.bashrc: executed by bash(1) for non-login shells.
# see /usr/share/doc/bash/examples/startup-files (in the package bash-doc)
# for examples

# If not running interactively, don't do anything
case $- in
    *i*) ;;
      *) return;;
esac

# Em sessões acessadas via SSH, troca automaticamente o terminal para o byobu
[[ -r "$HOME/.local/bin/ssh-byobu" ]] && source -- "$HOME/.local/bin/ssh-byobu"

# ble.sh (histórico fantasma com Tab) — carregado no topo com --attach=none e anexado no final
[[ -r "$HOME/.local/share/blesh/ble.sh" ]] && source -- "$HOME/.local/share/blesh/ble.sh" --attach=none

# don't put duplicate lines or lines starting with space in the history.
# See bash(1) for more options
HISTCONTROL=ignoreboth

# append to the history file, don't overwrite it
shopt -s histappend

# for setting history length see HISTSIZE and HISTFILESIZE in bash(1)
HISTSIZE=1000
HISTFILESIZE=2000

# check the window size after each command and, if necessary,
# update the values of LINES and COLUMNS.
shopt -s checkwinsize

# If set, the pattern "**" used in a pathname expansion context will
# match all files and zero or more directories and subdirectories.
#shopt -s globstar

# make less more friendly for non-text input files, see lesspipe(1)
[ -x /usr/bin/lesspipe ] && eval "$(SHELL=/bin/sh lesspipe)"

# set variable identifying the chroot you work in (used in the prompt below)
if [ -z "${debian_chroot:-}" ] && [ -r /etc/debian_chroot ]; then
    debian_chroot=$(cat /etc/debian_chroot)
fi

# set a fancy prompt (non-color, unless we know we "want" color)
case "$TERM" in
    xterm-color|*-256color) color_prompt=yes;;
esac

# uncomment for a colored prompt, if the terminal has the capability; turned
# off by default to not distract the user: the focus in a terminal window
# should be on the output of commands, not on the prompt
#force_color_prompt=yes

if [ -n "$force_color_prompt" ]; then
    if [ -x /usr/bin/tput ] && tput setaf 1 >&/dev/null; then
	# We have color support; assume it's compliant with Ecma-48
	# (ISO/IEC-6429). (Lack of such support is extremely rare, and such
	# a case would tend to support setf rather than setaf.)
	color_prompt=yes
    else
	color_prompt=
    fi
fi

if [ "$color_prompt" = yes ]; then
    PS1='${debian_chroot:+($debian_chroot)}\[\033[01;32m\]\u@\h\[\033[00m\]:\[\033[01;34m\]\w\[\033[00m\]\$ '
    PROMPT_COMMAND='_prompt_newline'

else
    PS1='${debian_chroot:+($debian_chroot)}\u@\h:\w\$ '
    PROMPT_COMMAND='_prompt_newline'

fi
unset color_prompt force_color_prompt

# If this is an xterm set the title to user@host:dir
case "$TERM" in
xterm*|rxvt*)
    PS1="\[\e]0;${debian_chroot:+($debian_chroot)}\u@\h: \w\a\]$PS1"
    ;;

*)
    ;;
esac

# enable color support of ls and also add handy aliases
if [ -x /usr/bin/dircolors ]; then
    test -r ~/.dircolors && eval "$(dircolors -b ~/.dircolors)" || eval "$(dircolors -b)"
    alias ls='ls --color=auto'
    #alias dir='dir --color=auto'
    #alias vdir='vdir --color=auto'

    alias grep='grep --color=auto'
    alias fgrep='fgrep --color=auto'
    alias egrep='egrep --color=auto'
fi

# colored GCC warnings and errors
#export GCC_COLORS='error=01;31:warning=01;35:note=01;36:caret=01;32:locus=01:quote=01'

# some more ls aliases
alias ll='ls -alF'
alias la='ls -A'
alias l='ls -CF'

# Add an "alert" alias for long running commands.  Use like so:
#   sleep 10; alert
alias alert='notify-send --urgency=low -i "$([ $? = 0 ] && echo terminal || echo error)" "$(history|tail -n1|sed -e '\''s/^\s*[0-9]\+\s*//;s/[;&|]\s*alert$//'\'')"'

# Alias definitions.
# You may want to put all your additions into a separate file like
# ~/.bash_aliases, instead of adding them here directly.
# See /usr/share/doc/bash-doc/examples in the bash-doc package.

if [ -f ~/.bash_aliases ]; then
    . ~/.bash_aliases
fi

# enable programmable completion features (you don't need to enable
# this, if it's already enabled in /etc/bash.bashrc and /etc/profile
# sources /etc/bash.bashrc).
if ! shopt -oq posix; then
  if [ -f /usr/share/bash-completion/bash_completion ]; then
    . /usr/share/bash-completion/bash_completion
  elif [ -f /etc/bash_completion ]; then
    . /etc/bash_completion
  fi
fi

export NVM_DIR="$HOME/.nvm"
[ -s "$NVM_DIR/nvm.sh" ] && \. "$NVM_DIR/nvm.sh"  # This loads nvm
[ -s "$NVM_DIR/bash_completion" ] && \. "$NVM_DIR/bash_completion"  # This loads nvm bash_completion

# >>> Codex installer >>>
export PATH="/home/mine/.local/bin:$PATH"
# <<< Codex installer <<<

# Histórico global e projeto madcap (.mc) ativo compartilhado entre terminais
_LAST_DIR_FILE="${XDG_STATE_HOME:-$HOME/.local/state}/last_dir"

_save_last_dir() {
	local dir="${1:-$PWD}"
	mkdir -p "${_LAST_DIR_FILE%/*}"
	printf '%s\n' "$dir" > "${_LAST_DIR_FILE}.tmp.$$" 2>/dev/null \
		&& mv -f "${_LAST_DIR_FILE}.tmp.$$" "$_LAST_DIR_FILE" 2>/dev/null
}

# Procura um diretório .mc (madcap) subindo a partir do caminho informado.
# Define _MC_ID e _MC_PWD quando encontra; caso contrário limpa ambos.
_mc_find_repo() {
	local dir="${1:-$PWD}" id="" pwd_val=""
	_MC_ID=""
	_MC_PWD=""
	while :; do
		if [[ -r "$dir/.mc/id" ]]; then
			IFS= read -r id < "$dir/.mc/id"
			if [[ -n $id ]]; then
				_MC_ID="$id"
				if [[ -r "$dir/.mc/pwd" ]]; then
					IFS= read -r pwd_val < "$dir/.mc/pwd"
				fi
				if [[ -n $pwd_val && -d $pwd_val ]]; then
					_MC_PWD="$pwd_val"
				else
					_MC_PWD="$dir"
				fi
				return 0
			fi
		fi
		[[ $dir == "/" || $dir != */* ]] && break
		dir="${dir%/*}"
		[[ -z $dir ]] && dir="/"
	done
	return 1
}

_save_mc_if_repo() {
	if _mc_find_repo "${1:-$PWD}"; then
		_save_last_dir "$_MC_PWD"
	fi
}

# Ao abrir um terminal novo na home, vai automaticamente para o projeto madcap fixado
if [[ -z ${NO_LAST_DIR:-} && -z ${_LAST_DIR_RESTORED:-} && $PWD == "$HOME" && -r $_LAST_DIR_FILE ]]; then
	IFS= read -r _saved_dir < "$_LAST_DIR_FILE"
	if [[ -n $_saved_dir && -d $_saved_dir && $_saved_dir != "$HOME" ]] && _mc_find_repo "$_saved_dir"; then
		builtin cd -- "$_MC_PWD" 2>/dev/null || true
	fi
	unset _saved_dir
fi
unset NO_LAST_DIR
_LAST_DIR_RESTORED=1
_last_pwd="$PWD"

cd() {
	builtin cd "$@" || return
	if [[ $BASH_SUBSHELL -eq 0 ]]; then
		_last_pwd="$PWD"
		_save_mc_if_repo "$PWD"
	fi
}

# Cores dos projetos madcap (id -> cor hex) para o título nativo do i3
declare -A _MC_PROJECT_COLORS=(
	[madcap]="#c678dd"
	[dotfiles]="#61afef"
)
_MC_DEFAULT_COLOR="#c678dd"
_MC_NON_MC_COLOR="#888888"
_last_i3_title_fmt=""

# Atualiza o título da janela (OSC 0) e o title_format nativo do i3
_set_terminal_title() {
	local titulo cor fmt
	if _mc_find_repo "$PWD"; then
		titulo=$'\ue0a0 '"$_MC_ID"
		cor="${_MC_PROJECT_COLORS[$_MC_ID]:-$_MC_DEFAULT_COLOR}"
		fmt="<span foreground='${cor}' weight='bold'> %title</span>"
	else
		if [[ $PWD == "$HOME" ]]; then
			titulo="~"
		elif [[ $PWD == "$HOME/"* ]]; then
			titulo="~/${PWD#"$HOME"/}"
		else
			titulo="$PWD"
		fi
		fmt="<span foreground='${_MC_NON_MC_COLOR}'> %title</span>"
	fi
	printf '\e]0;%s\a' "$titulo"
	if [[ -n ${WINDOWID:-} && $fmt != "$_last_i3_title_fmt" ]] && command -v i3-msg >/dev/null 2>&1; then
		if [[ $(i3-msg "[id=${WINDOWID}] title_format \"${fmt}\"" 2>/dev/null) == *'"success":true'* ]]; then
			_last_i3_title_fmt="$fmt"
		fi
	fi
}

# Starship prompt
# caminho do prompt sem o /home/mine: relativo ao home, vazio no próprio home;
# fora do home continua absoluto. O starship lê isso do env_var.PROMPT_DIR
_prompt_dir() {
	if [[ $PWD == "$HOME" ]]; then
		unset PROMPT_DIR
	else
		export PROMPT_DIR="${PWD#"$HOME"/}"
	fi
}

_bash_precmd() {
	# sincroniza o histórico global a cada comando (quando ble.sh está ativo, history_share=1 cuida disso)
	if [[ -z ${BLE_VERSION:-} ]]; then
		if [[ -n ${_hist_ready:-} ]]; then
			history -a
			history -c
			history -r
		else
			_hist_ready=1
		fi
	fi

	# captura mudanças de diretório fora de cd (ex.: pushd/popd)
	if [[ $PWD != "$_last_pwd" ]]; then
		_last_pwd="$PWD"
		_save_mc_if_repo "$PWD"
	fi

	if [[ -n ${_going_home:-} ]]; then
		STARSHIP_CMD_STATUS=0
	fi

	_prompt_dir
	_set_terminal_title
}

_prompt_newline() {
	if [[ -n ${_ble_app_onwinch_Suppress:-} ]]; then
		return
	fi
	if [[ -n ${_going_home:-} ]]; then
		unset _going_home
		if [[ -r /dev/tty && -w /dev/tty ]]; then
			local pos row rows cols
			IFS= builtin read -rs -t 0.1 -d R -p $'\e[6n' pos </dev/tty 2>/dev/tty
			pos="${pos##*$'\e['}"
			row="${pos%%;*}"
			builtin read -r rows cols < <(stty size </dev/tty 2>/dev/null)
			if [[ $row =~ ^[0-9]+$ && $rows =~ ^[0-9]+$ && $row -ge $rows ]]; then
				printf '\e[1A\r\e[2K\e[1T\e[%d;1H' "$rows"
				return
			fi
		fi
		printf '\e[1A\r\e[2K'
		return
	fi
	echo -ne "\n"
}

starship_precmd_user_func="_bash_precmd"
eval "$(starship init bash)"

# Prompt ancorado no rodapé do terminal, ao abrir, no Ctrl+L e no Super+z
if [[ $- == *i* ]]; then
	# limpa a tela e desenha as linhas de cima do prompt, se ele tiver mais de uma,
	# logo acima da última linha; o readline redesenha só a última
	_prompt_to_bottom() {
		local prompt="${PS1@P}"
		local head="" rows
		[[ $prompt == *$'\n'* ]] && head="${prompt%$'\n'*}"
		rows=$(printf '%s' "$head" | grep -c '')
		printf '\e[H\e[2J\e[%sH' "$(( $(tput lines) - rows ))"
		[[ -n $head ]] && printf '%s\n' "$head"
	}
	# reancora o conteúdo atual + prompt no rodapé sem limpar a tela (acionado via SIGURG no Super+z)
	_anchor_bottom() {
		[[ -n ${_ble_app_onwinch_Suppress:-} ]] && return
		[[ -r /dev/tty && -w /dev/tty ]] || return
		local pos row col rows cols diff
		IFS= builtin read -rs -t 0.2 -d R -p $'\e[6n' pos </dev/tty 2>/dev/tty || return
		pos="${pos##*$'\e['}"
		row="${pos%%;*}"
		col="${pos#*;}"
		builtin read -r rows cols < <(stty size </dev/tty 2>/dev/null)
		if [[ $row =~ ^[0-9]+$ && $col =~ ^[0-9]+$ && $rows =~ ^[0-9]+$ ]]; then
			diff=$(( rows - row ))
			if (( diff > 0 )); then
				printf '\e[%dT\e[%d;%dH' "$diff" "$rows" "$col" >/dev/tty
			fi
		fi
	}
	# volta para a home (acionado via SIGUSR1 no Super+c)
	_go_home() {
		_going_home=1
		builtin cd -- "$HOME" || return
		_last_pwd="$PWD"
	}
	printf '\e[%sH' "$(tput lines)"
	[[ -z ${BLE_VERSION:-} ]] && bind -x '"\C-l": _prompt_to_bottom'
	trap _anchor_bottom URG
	trap _go_home USR1
	trap ':' WINCH
fi

[[ ! ${BLE_VERSION-} ]] || ble-attach
