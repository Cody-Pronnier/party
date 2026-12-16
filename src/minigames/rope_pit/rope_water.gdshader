shader_type spatial;
// Mer tropicale de « Tire-Corde » : dégradé eau peu profonde → large, reflets qui ondulent et
// écume animée autour de l'île et des îlots.

uniform vec3 deep_color : source_color = vec3(0.09, 0.4, 0.72);
uniform vec3 shallow_color : source_color = vec3(0.2, 0.78, 0.84);
uniform vec4 islands[12]; // xy = centre, z = rayon (en mètres)
uniform int island_count = 0;

varying vec3 world_pos;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 p = world_pos.xz;
	float shore = 0.0;
	float foam = 0.0;
	for (int i = 0; i < island_count; i++) {
		vec2 offset = p - islands[i].xy;
		float edge = length(offset) - islands[i].z;
		shore = max(shore, smoothstep(3.0, 0.0, edge));
		float wobble = sin(TIME * 1.6 + atan(offset.y, offset.x) * 7.0 + float(i)) * 0.12;
		foam = max(foam, smoothstep(0.32, 0.0, abs(edge - 0.35 - wobble - 0.15 * sin(TIME * 1.1 + float(i)))));
	}
	vec3 color = mix(deep_color, shallow_color, shore);
	// Reflets : bandes douces qui ondulent.
	float waves = sin(p.x * 0.45 + TIME * 0.7 + sin(p.y * 0.3 + TIME * 0.4) * 2.2) * sin(p.y * 0.5 - TIME * 0.55);
	float sparkle = smoothstep(0.78, 1.0, waves);
	color = mix(color, vec3(1.0), sparkle * 0.22 + foam * 0.85);
	ALBEDO = color;
	ROUGHNESS = 0.18;
	SPECULAR = 0.6;
}
