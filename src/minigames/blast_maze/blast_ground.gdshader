shader_type spatial;
render_mode diffuse_lambert, specular_disabled;
// Sol de la carrière de « Labyrinthe explosif » : terre ocre irrégulière et cailloux,
// calculés en coordonnées monde.

uniform vec3 dirt_light : source_color = vec3(0.9, 0.7, 0.47);
uniform vec3 dirt_dark : source_color = vec3(0.8, 0.58, 0.38);
uniform vec3 pebble_color : source_color = vec3(0.62, 0.46, 0.36);

varying vec3 world_position;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
}

void vertex() {
	world_position = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 p = world_position.xz;
	float n = noise(p * 0.3) * 0.65 + noise(p * 1.4) * 0.35;
	vec3 color = mix(dirt_dark, dirt_light, smoothstep(0.25, 0.75, n));
	// Cailloux : une cellule sur cinq porte un petit galet.
	vec2 cell = floor(p * 1.5);
	vec2 local = fract(p * 1.5);
	float id = hash(cell);
	vec2 center = vec2(hash(cell + 3.1), hash(cell + 7.7)) * 0.6 + 0.2;
	float pebble = step(0.8, id) * smoothstep(0.16, 0.11, length(local - center));
	color = mix(color, pebble_color, pebble);
	ALBEDO = color;
	ROUGHNESS = 1.0;
}
