# Configuração minimalista do ble.sh (Bash Line Editor)
# Mantém apenas: ghost history (aceito com Tab), Ctrl+C limpo e rodapé no Ctrl+L/Super+z.
# Demais recursos extras do ble.sh são desativados para preservar o comportamento padrão do Bash.

# Ghost history instantâneo vindo apenas do histórico
bleopt complete_auto_complete=1
bleopt complete_auto_complete_opts='syntax-disabled'
bleopt complete_auto_delay=0

# Texto fantasma cinza sutil e sem fundo (compatível com Alacritty transparente)
ble-face -s auto_complete fg=242

# Desativa seletor interativo no Tab duplo, menu automático, filtro e completamento ambíguo
bleopt complete_ambiguous=
bleopt complete_menu_complete=
bleopt complete_menu_filter=
bleopt complete_auto_menu=
bleopt complete_menu_color=
bleopt complete_menu_color_match=
builtin bind 'set skip-completed-text       off'
builtin bind 'set colored-stats             off'
builtin bind 'set colored-completion-prefix off'

# Visual limpo: sem syntax highlighting, marcas "[ble: ...]" nem bell visual
bleopt highlight_syntax=
bleopt highlight_filename=
bleopt highlight_variable=
bleopt prompt_eol_mark=''
bleopt exec_errexit_mark=
bleopt exec_elapsed_mark=
bleopt exec_exit_mark=
bleopt edit_marker=
bleopt edit_marker_error=
bleopt edit_bell=
bleopt decode_error_@_vbell=
# O PROMPT_COMMAND (.bashrc) imprime uma linha em branco via _prompt_newline
bleopt prompt_command_changes_layout=1

# Desativa expansões mágicas e validação extra ao dar Enter
bleopt edit_magic_expand=
bleopt edit_magic_accept=

# Sincroniza o histórico global em tempo real entre terminais
bleopt history_share=1

# Aceita a sugestão fantasma do histórico com Tab
# (quando não há sugestão visível, Tab executa o autocompletar padrão do Bash)
ble-bind -m auto_complete -f 'TAB' auto_complete/insert
ble-bind -m auto_complete -f 'C-i' auto_complete/insert

# Comportamento padrão do Readline no modo emacs (sem magic space/slash nem multilinha),
# mantendo o Ctrl+C limpo (discard-line sem imprimir ^C)
function _ble_minimal_emacs_hook {
  ble-bind -m emacs -f 'SP' self-insert
  ble-bind -m emacs -f '/'  self-insert
  ble-bind -m emacs -f 'C-m' 'accept-line syntax'
  ble-bind -m emacs -f 'RET' 'accept-line syntax'
  ble-bind -m emacs -f 'C-j' 'accept-line syntax'
  ble-bind -m emacs -f 'C-c' discard-line
  ble-bind -m isearch -f 'C-m' isearch/accept-line
  ble-bind -m isearch -f 'RET' isearch/accept-line
}
blehook/eval-after-load keymap_emacs _ble_minimal_emacs_hook

# Mantém Ctrl+L ancorando o prompt no rodapé (equivalente a _prompt_to_bottom)
function ble/widget/clear-screen-bottom {
  ble-edit/content/clear-arg
  ble/edit/enter-command-layout
  _ble_prompt_trim_opwd=
  ble/textarea#invalidate
  local -a DRAW_BUFF=()
  ble/canvas/panel/goto-top-dock.draw
  ble/canvas/bflush.draw
  ble/util/buffer "$_ble_term_clear"
  ble/util/buffer $'\e['"${LINES}"'H'
  _ble_canvas_x=0 _ble_canvas_y=0
  ble/term/visible-bell/cancel-erasure
  ble/edit/leave-command-layout
}
ble-bind -f 'C-l' clear-screen-bottom

# Reancora o conteúdo e o prompt no rodapé após o redimensionamento (Super+z / WINCH)
function _ble_anchor_bottom_on_winch {
  ((_ble_edit_attached)) && [[ $_ble_term_state == internal ]] &&
    ! ble/edit/is-command-layout && ! ble/util/is-running-in-subshell ||
      return 0
  declare -F _anchor_bottom >/dev/null && _anchor_bottom
}
blehook WINCH+=_ble_anchor_bottom_on_winch
