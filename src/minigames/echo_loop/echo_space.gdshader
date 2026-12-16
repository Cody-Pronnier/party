shader_type sky;
// Ciel d'« Échos » : dégradé violet, deux nébuleuses et un champ d'étoiles (statique, pour que le
// reflet du ciel n'ait pas à être recalculé à chaque image).

uniform vec3 top_color : source_color = vec3(0.09, 0.05, 0.22);
uniform vec3 bottom_color : source_color = vec3(0.03, 0.02, 0.1);
uniform vec3 nebula_a : source_color = vec3(0.6, 0.18, 0.85);
uniform vec3 nebula_b : source_color = vec3(0.12, 0.55, 0.95);

float hash3(vec3 p) {
	p = fract(p * 0.3183099 + 0.1);
	p *= 17.0;
	return fract(p.x * p.y * p.z * (p.x + p.y + p.z));
}

float noise3(vec3 x) {
	vec3 i = floor(x);
	vec3 f = fract(x);
	f = f * f * (3.0 - 2.0 * f);
	return mix(
		mix(mix(hash3(i), hash3(i + vec3(1, 0, 0)), f.x), mix(hash3(i + vec3(0, 1, 0)), hash3(i + vec3(1, 1, 0)), f.x), f.y),
		mix(mix(hash3(i + vec3(0, 0, 1)), hash3(i + vec3(1, 0, 1)), f.x), mix(hash3(i + vec3(0, 1, 1)), hash3(i + vec3(1, 1, 1)), f.x), f.y),
		f.z);
}

float fbm(vec3 p) {
	float value = 0.0;
	float amplitude = 0.5;
	for (int i = 0; i < 5; i++) {
		value += amplitude * noise3(p);
		p *= 2.03;
		amplitude *= 0.5;
	}
	return value;
}

float stars(vec3 dir, float scale, float density, float size) {
	vec3 p = dir * scale;
	vec3 cell = floor(p);
	float h = hash3(cell);
	if (h > density) {
		return 0.0;
	}
	vec3 center = vec3(hash3(cell + 11.1), hash3(cell + 23.7), hash3(cell + 37.3)) * 0.6 + 0.2;
	float d = length(fract(p) - center);
	return smoothstep(size, 0.0, d) * (0.5 + h / density * 0.5);
}

void sky() {
	vec3 dir = EYEDIR;
	vec3 color = mix(bottom_color, top_color, dir.y * 0.5 + 0.5);
	float cloud_a = smoothstep(0.42, 0.82, fbm(dir * 2.2));
	float cloud_b = smoothstep(0.5, 0.88, fbm(dir * 3.4 + vec3(5.2, 1.3, 7.7)));
	color += nebula_a * cloud_a * 0.5 + nebula_b * cloud_b * 0.38;
	color += vec3(1.0) * stars(dir, 110.0, 0.14, 0.12);
	color += vec3(0.8, 0.9, 1.0) * stars(dir, 50.0, 0.05, 0.1) * 1.6;
	color += vec3(1.0, 0.85, 0.95) * stars(dir, 22.0, 0.03, 0.07) * 2.5;
	COLOR = color;
}
