#version 330
in vec2 texcoord;
uniform sampler2D tex;
uniform float opacity;

vec4 default_post_processing(vec4 c);

vec4 window_shader() {
  vec2 texsize = textureSize(tex, 0);
  vec4 c = texture2D(tex, texcoord / texsize, 0);

  // Estado normal (focado = 1.0, desfocado = 0.95): comportamento padrão do Alacritty
  if (opacity >= 0.94) {
    return default_post_processing(c);
  }

  // Durante a animação de geometria (opacity em [0.12, 0.68]): texto oculto e fundo claro translúcido
  // Após a geometria concluir (opacity em [0.68, 0.94]): fundo claro some e texto entra com fade-in limpo
  float bg_in = smoothstep(0.0, 0.10, opacity);
  float reveal = smoothstep(0.68, 0.94, opacity);
  float bg_a = bg_in * (1.0 - reveal) * 0.18;

  vec4 text_col = c * reveal;
  vec4 bg_col = vec4(bg_a, bg_a, bg_a, bg_a);
  return text_col + bg_col * (1.0 - text_col.a);
}
