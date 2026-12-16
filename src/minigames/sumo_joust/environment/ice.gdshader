shader_type spatial;
// Glace stylisée : dessus bleuté avec fissures (cellules de Voronoï), reflets brillants,
// flancs plus profonds et translucides.

uniform vec4 top_color : source_color = vec4(0.80, 0.91, 0.98, 1.0);
uniform vec4 deep_color : source_color = vec4(0.42, 0.74, 0.92, 1.0);
uniform vec4 crack_color : source_color = vec4(0.97, 1.0, 1.0, 1.0);
uniform vec4 side_color : source_color = vec4(0.36, 0.70, 0.90, 1.0);
uniform float cell_size = 2.6;
uniform float crack_width = 0.06;

varying vec3 world_pos;
varying vec3 world_normal;

vec2 hash2(vec2 p) {
	p = vec2(dot(p, vec2(127.1, 311.7)), dot(p, vec2(269.5, 183.3)));
	return fract(sin(p) * 43758.5453);
}

// Renvoie (distance au bord de cellule le plus proche, valeur aléatoire de la cellule).
vec2 voronoi(vec2 p) {
	vec2 cell = floor(p);
	vec2 local = fract(p);
	float d1 = 8.0;
	float d2 = 8.0;
	float id = 0.0;
	for (int y = -1; y <= 1; y++) {
		for (int x = -1; x <= 1; x++) {
			vec2 offset = vec2(float(x), float(y));
			vec2 h = hash2(cell + offset);
			float d = length(offset + h - local);
			if (d < d1) {
				d2 = d1;
				d1 = d;
				id = h.x;
			} else if (d < d2) {
				d2 = d;
			}
		}
	}
	return vec2(d2 - d1, id);
}

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	float top = smoothstep(0.6, 0.9, world_normal.y);
	vec2 v = voronoi(world_pos.xz / cell_size);
	vec2 fine = voronoi(world_pos.xz / (cell_size * 0.35) + 7.3);
	float crack = 1.0 - smoothstep(0.0, crack_width, v.x);
	float fine_crack = (1.0 - smoothstep(0.0, crack_width * 0.6, fine.x)) * 0.35;
	// Chaque plaque a une teinte légèrement différente.
	vec3 plate = mix(top_color.rgb, deep_color.rgb, v.y * 0.45 + 0.1);
	vec3 top_albedo = mix(plate, crack_color.rgb, clamp(crack + fine_crack, 0.0, 1.0));
	float depth = clamp(-world_pos.y * 0.6, 0.0, 1.0);
	vec3 side_albedo = mix(side_color.rgb, side_color.rgb * 0.7, depth);
	ALBEDO = mix(side_albedo, top_albedo, top);
	ROUGHNESS = mix(0.3, mix(0.06, 0.5, crack), top);
	SPECULAR = 0.7;
	// Rebord lumineux façon glace.
	float fresnel = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.0);
	EMISSION = side_color.rgb * fresnel * 0.35 * (1.0 - top);
	RIM = 0.3;
	RIM_TINT = 0.7;
}
