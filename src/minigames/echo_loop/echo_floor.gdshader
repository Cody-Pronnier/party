shader_type spatial;
// Sol de l'arène « Échos » : violet profond, quadrillage lumineux et halo au centre.

uniform vec2 half_size = vec2(8.0, 5.5);
uniform vec3 base_color : source_color = vec3(0.17, 0.12, 0.38);
uniform vec3 center_color : source_color = vec3(0.32, 0.22, 0.66);
uniform vec3 line_color : source_color = vec3(0.31, 0.85, 1.0);

varying vec3 world_pos;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 p = world_pos.xz;
	vec2 grid = abs(fract(p - 0.5) - 0.5) / fwidth(p);
	float line = 1.0 - min(min(grid.x, grid.y), 1.0);
	float r = length(p / half_size);
	vec3 color = mix(center_color, base_color, smoothstep(0.0, 1.1, r));
	// Anneaux concentriques discrets (motif « onde »).
	float wave = smoothstep(0.92, 1.0, sin(r * 18.0 - TIME * 1.5) * 0.5 + 0.5) * 0.12;
	ALBEDO = color + line_color * (line * 0.18 + wave);
	EMISSION = line_color * line * 0.35;
	ROUGHNESS = 0.85;
}
