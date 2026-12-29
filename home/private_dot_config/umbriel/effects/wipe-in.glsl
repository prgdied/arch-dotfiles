// Window opening: diagonal corner wipe, bottom-right to top-left (port of niri's window-open shader).
float ease_curve(float x) {
  return x < 0.5 ? 4.0 * x * x * x : 1.0 - pow(-2.0 * x + 2.0, 3.0) / 2.0;
}

vec4 animation(vec2 uv) {
  float dist = dot(uv - vec2(1.0, 1.0), vec2(-1.0, -1.0)) / 2.0;
  return dist > ease_curve(umbriel_clamped_progress) ? vec4(0.0) : umbriel_sample(uv);
}
