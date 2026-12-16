shader_type spatial;
// Bâche de peintre en toile écrue, constellée de taches de peinture (procédural, sans texture).

uniform vec3 base_color : source_color = vec3(0.8, 0.74, 0.64);
uniform float cell_size = 5.0;

varying vec3 world_pos;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

vec3 paint(float t) {
	int i = int(t * 6.0);
	if (i == 0) return vec3(0.95, 0.3, 0.35);
	if (i == 1) return vec3(0.25, 0.6, 0.98);
	if (i == 2) return vec3(1.0, 0.8, 0.2);
	if (i == 3) return vec3(0.3, 0.8, 0.5);
	if (i == 4) return vec3(0.7, 0.42, 0.95);
	return vec3(1.0, 0.55, 0.2);
}

void fragment() {
	vec2 p = world_pos.xz;
	vec3 col = base_color;
	// Trame de la toile et grands plis.
	col += (sin(p.x * 38.0) * sin(p.y * 38.0)) * 0.012;
	col *= 0.95 + 0.05 * sin(p.x * 0.31 + sin(p.y * 0.23) * 2.0);
	float glossy = 0.0;
	vec2 g = floor(p / cell_size);
	for (int x = -1; x <= 1; x++) {
		for (int y = -1; y <= 1; y++) {
			vec2 c = g + vec2(float(x), float(y));
			float h = hash(c);
			if (h > 0.5) continue;
			vec2 center = (c + 0.2 + 0.6 * vec2(hash(c + 3.1), hash(c + 5.3))) * cell_size;
			float r = mix(0.45, 1.5, hash(c + 7.7));
			vec2 d = p - center;
			float a = atan(d.y, d.x);
			float edge = r * (1.0 + 0.2 * sin(a * 5.0 + h * 40.0) + 0.1 * sin(a * 11.0 + h * 13.0));
			float m = step(length(d), edge);
			for (int k = 0; k < 5; k++) {
				vec2 o = (vec2(hash(c + float(k) * 4.3), hash(c + float(k) * 9.1)) - 0.5) * r * 4.5;
				m = max(m, step(length(d - o), r * 0.16 * (1.0 + hash(c + float(k)))));
			}
			if (m > 0.5) {
				col = paint(hash(c + 1.3)) * 0.82;
				glossy = 1.0;
			}
		}
	}
	ALBEDO = col;
	ROUGHNESS = mix(0.95, 0.35, glossy);
	SPECULAR = mix(0.2, 0.5, glossy);
}
