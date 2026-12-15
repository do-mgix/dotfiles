#!/usr/bin/env bash
# Detecta se o terminal atual está sendo acessado por um servidor SSH
# e, nesse caso, troca a sessão interativa para o byobu.
#
# Uso:
#   - Como script carregado no ~/.bashrc (source): executa `exec byobu`
#     automaticamente em sessões SSH interativas fora de byobu/tmux/screen.
#   - Standalone:
#       ssh-byobu --check   Retorna 0 se a sessão atual vem de SSH, 1 caso contrário.
#       ssh-byobu           Inicia o byobu se estiver em sessão SSH elegível.
#
# Variáveis para desabilitar pontualmente:
#   NO_BYOBU=1 | BYOBU_DISABLE=1 | LC_BYOBU=0

_is_ssh_session() {
	if [[ -n ${SSH_CONNECTION:-}${SSH_CLIENT:-}${SSH_TTY:-} ]]; then
		return 0
	fi

	# Fallback: percorre a cadeia de processos pais em /proc procurando sshd
	local pid=$$ ppid comm line
	while [[ $pid =~ ^[0-9]+$ && $pid -gt 1 ]]; do
		[[ -r "/proc/$pid/comm" ]] || break
		IFS= read -r comm < "/proc/$pid/comm"
		if [[ $comm == sshd || $comm == sshd-session ]]; then
			return 0
		fi
		ppid=""
		if [[ -r "/proc/$pid/status" ]]; then
			while IFS= read -r line; do
				if [[ $line == PPid:* ]]; then
					ppid="${line#PPid:}"
					ppid="${ppid//[[:space:]]/}"
					break
				fi
			done < "/proc/$pid/status"
		fi
		[[ -n $ppid && $ppid != "$pid" ]] || break
		pid="$ppid"
	done

	return 1
}

_inside_multiplexer() {
	[[ -n ${TMUX:-}${STY:-}${BYOBU_RUN_DIR:-}${BYOBU_BACKEND:-} ]] \
		|| [[ ${TERM:-} == screen* || ${TERM:-} == tmux* ]]
}

_ssh_byobu_should_launch() {
	local sourced="${1:-0}"

	# Desabilitado explicitamente pelo usuário ou cliente SSH
	if [[ -n ${NO_BYOBU:-} || ${BYOBU_DISABLE:-} == 1 || ${LC_BYOBU:-} == 0 ]]; then
		return 1
	fi

	# Ao carregar no .bashrc, exige shell interativo; sempre exige TTY real e TERM válido
	if [[ $sourced == 1 && $- != *i* ]]; then
		return 1
	fi
	[[ -t 0 && -t 1 ]] || return 1
	[[ ${TERM:-} != dumb ]] || return 1

	# Só atua em sessões SSH e evita aninhamento/loop dentro de byobu/tmux/screen
	_is_ssh_session || return 1
	_inside_multiplexer && return 1
	command -v byobu >/dev/null 2>&1 || return 1

	return 0
}

if [[ ${BASH_SOURCE[0]} != "$0" ]]; then
	# Modo source (via ~/.bashrc)
	if _ssh_byobu_should_launch 1; then
		unset -f _is_ssh_session _inside_multiplexer _ssh_byobu_should_launch
		exec byobu
	fi
	unset -f _is_ssh_session _inside_multiplexer _ssh_byobu_should_launch
else
	# Modo executável standalone
	case "${1:-}" in
		--check)
			if _is_ssh_session; then
				echo "ssh"
				exit 0
			fi
			echo "local"
			exit 1
			;;
		-h|--help)
			echo "Uso: $(basename "$0") [--check]"
			echo "  Sem argumentos: inicia o byobu se a sessão atual for via SSH (fora de tmux/screen/byobu)."
			echo "  --check: retorna 0 ('ssh') se a sessão atual veio de um servidor SSH, ou 1 ('local')."
			exit 0
			;;
		"")
			if _ssh_byobu_should_launch 0; then
				exec byobu
			fi
			;;
		*)
			echo "Opção desconhecida: $1" >&2
			exit 2
			;;
	esac
fi
