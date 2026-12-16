shader_type spatial;
// Mer polaire stylisée : petites vagues animées, reflets et écume près de la banquise.

uniform vec4 deep_color : source_color = vec4(0.04, 0.22, 0.42, 1.0);
uniform vec4 shallow_color : source_color = vec4(0.18, 0.62, 0.78, 1.0);
uniform vec4 foam_color : source_color = vec4(0.92, 0.97, 1.0, 1.0);
uniform float wave_height = 0.12;
uniform float wave_speed = 0.6;
// Rayon du bloc de glace central (pour l'écume qui l'entoure).
uniform float iceberg_radius = 9.0;

varying vec3 world_pos;

float waves(vec2 p, float t) {
	return sin(p.x * 0.45 + t) * 0.5
		+ sin(p.y * 0.6 - t * 1.3) * 0.35
		+ sin((p.x + p.y) * 1.1 + t * 1.7) * 0.15;
}

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float t = TIME * wave_speed;
	VERTEX.y += waves(world_pos.xz, t) * wave_height;
	// Normale approchée par différences finies.
	float e = 0.3;
	float hx = waves(world_pos.xz + vec2(e, 0.0), t) - waves(world_pos.xz - vec2(e, 0.0), t);
	float hz = waves(world_pos.xz + vec2(0.0, e), t) - waves(world_pos.xz - vec2(0.0, e), t);
	NORMAL = normalize(vec3(-hx * wave_height / e, 1.0, -hz * wave_height / e));
}

void fragment() {
	float distance_to_ice = length(world_pos.xz) - iceberg_radius;
	float shallow = 1.0 - smoothstep(0.0, 14.0, distance_to_ice);
	vec3 color = mix(deep_color.rgb, shallow_color.rgb, shallow * 0.8);
	// Bande d'écume ondulante autour de l'iceberg.
	float foam_line = sin(distance_to_ice * 3.0 - TIME * 2.0) * 0.5 + 0.5;
	float foam = (1.0 - smoothstep(0.0, 1.6, distance_to_ice)) * step(0.45, foam_line);
	// Légères variations de teinte au large.
	float tint = waves(world_pos.xz * 0.35, TIME * wave_speed * 0.5) * 0.5 + 0.5;
	color *= mix(0.9, 1.08, tint);
	color = mix(color, foam_color.rgb, clamp(foam, 0.0, 1.0));
	ALBEDO = color;
	ROUGHNESS = 0.08;
	METALLIC = 0.1;
	SPECULAR = 0.6;
	ALPHA = mix(0.78, 1.0, clamp(foam + (1.0 - shallow), 0.0, 1.0));
}
