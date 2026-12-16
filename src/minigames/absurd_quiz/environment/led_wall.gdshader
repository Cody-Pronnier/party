shader_type spatial;
render_mode unshaded;
// Mur d'écrans LED du plateau : points lumineux et vagues de couleurs qui défilent.

uniform vec2 cells = vec2(64.0, 22.0);
uniform float brightness = 0.5;

vec3 hsv(float h, float s, float v) {
	vec3 k = clamp(abs(mod(h * 6.0 + vec3(0.0, 4.0, 2.0), 6.0) - 3.0) - 1.0, 0.0, 1.0);
	return v * mix(vec3(1.0), k, s);
}

void fragment() {
	vec2 grid = UV * cells;
	vec2 id = floor(grid);
	vec2 local = fract(grid) - 0.5;
	float dot_mask = 1.0 - smoothstep(0.28, 0.4, length(local));
	float wave = sin(id.x * 0.22 + TIME * 1.6) + sin(id.y * 0.35 - TIME * 1.1) + sin((id.x + id.y) * 0.12 + TIME * 0.7);
	float hue = fract(0.78 + wave * 0.08 + TIME * 0.03);
	float value = 0.25 + 0.75 * smoothstep(-1.5, 2.5, wave);
	vec3 col = hsv(hue, 0.75, value) * brightness;
	ALBEDO = col * dot_mask + vec3(0.03, 0.01, 0.06) * (1.0 - dot_mask);
}
