# Configuração do ble.sh (Bash Line Editor)
# Exibe sugestões fantasma do histórico e aceita com Tab.

# Autosugestão instantânea vinda apenas do histórico
# (sem sugestão sintática, mantendo o Tab normal quando não há match no histórico)
bleopt complete_auto_complete=1
bleopt complete_auto_complete_opts='syntax-disabled'
bleopt complete_auto_delay=0

# Texto fantasma cinza sutil e sem fundo (compatível com Alacritty transparente)
ble-face -s auto_complete fg=242

# Visual limpo: sem marcas extras do ble.sh e sem destaque intrusivo de sintaxe
bleopt highlight_syntax=
bleopt highlight_filename=
bleopt highlight_variable=
bleopt prompt_eol_mark=
bleopt exec_errexit_mark=
bleopt exec_elapsed_mark=
bleopt exec_exit_mark=

# Sincroniza o histórico global em tempo real entre terminais
bleopt history_share=1

# Aceita a sugestão fantasma do histórico com Tab
# (quando não há sugestão visível, Tab executa o autocompletar padrão do Bash)
ble-bind -m auto_complete -f 'TAB' auto_complete/insert
ble-bind -m auto_complete -f 'C-i' auto_complete/insert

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
