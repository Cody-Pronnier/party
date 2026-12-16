shader_type spatial;
render_mode diffuse_lambert;
// Plateau de bureau en bois clair : lattes parallèles, veinures et petites variations de teinte,
// calculées en coordonnées monde.

uniform vec3 wood_light : source_color = vec3(0.86, 0.64, 0.42);
uniform vec3 wood_dark : source_color = vec3(0.7, 0.47, 0.29);
uniform float plank_width = 3.6;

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
	float plank = floor(p.y / plank_width);
	float tone = hash(vec2(plank, 4.2));
	// Veinures étirées le long des lattes.
	float grain = noise(vec2(p.x * 0.08 + plank * 13.0, p.y * 1.6));
	grain = sin(grain * 18.0 + p.y * 2.5) * 0.5 + 0.5;
	vec3 color = mix(wood_dark, wood_light, 0.45 + tone * 0.35);
	color *= 0.9 + grain * 0.12;
	// Joint sombre entre deux lattes.
	float seam = smoothstep(0.06, 0.0, fract(p.y / plank_width) * plank_width);
	color = mix(color, wood_dark * 0.6, seam);
	ALBEDO = color;
	ROUGHNESS = 0.55;
	SPECULAR = 0.35;
}
