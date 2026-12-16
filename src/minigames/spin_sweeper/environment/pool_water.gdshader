shader_type spatial;
// Eau de piscine : carrelage du fond déformé par les vaguelettes, reflets dansants (caustiques).

uniform vec3 shallow : source_color = vec3(0.32, 0.8, 0.95);
uniform vec3 deep : source_color = vec3(0.1, 0.5, 0.86);
uniform float tile_size = 1.25;

varying vec3 world_pos;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

float caustic(vec2 p, float t) {
	vec2 i = p;
	float c = 1.0;
	float inten = 0.005;
	for (int n = 0; n < 4; n++) {
		float tt = t * (1.0 - (3.5 / float(n + 1)));
		i = p + vec2(cos(tt - i.x) + sin(tt + i.y), sin(tt - i.y) + cos(tt + i.x));
		c += 1.0 / length(vec2(p.x / (sin(i.x + tt) / inten), p.y / (cos(i.y + tt) / inten)));
	}
	c /= 4.0;
	c = 1.17 - pow(c, 1.4);
	return clamp(pow(abs(c), 8.0), 0.0, 1.0);
}

void fragment() {
	vec2 p = world_pos.xz;
	float t = TIME * 0.6;
	vec2 q = p + 0.12 * vec2(sin(p.y * 1.3 + t * 2.0), cos(p.x * 1.1 + t * 1.7));
	vec2 g = abs(fract(q / tile_size) - 0.5);
	float grout = smoothstep(0.44, 0.48, max(g.x, g.y));
	float depth = clamp(length(p) / 22.0, 0.0, 1.0);
	vec3 col = mix(shallow, deep, depth * 0.7);
	col = mix(col, vec3(0.78, 0.95, 1.0), grout * 0.3);
	col += caustic(q * 0.35 + 20.0, t) * 0.35;
	ALBEDO = col;
	ROUGHNESS = 0.06;
	SPECULAR = 0.6;
	NORMAL_MAP = vec3(0.5 + 0.04 * sin(q.x * 3.0 + t * 3.0), 0.5 + 0.04 * cos(q.y * 3.0 + t * 2.5), 1.0);
}
