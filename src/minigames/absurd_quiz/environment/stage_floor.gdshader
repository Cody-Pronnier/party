shader_type spatial;
// Sol du plateau télé : laque sombre et brillante, anneaux néon qui s'éloignent du centre
// et rayons lumineux.

uniform vec3 base_color : source_color = vec3(0.07, 0.035, 0.14);
uniform vec3 neon_a : source_color = vec3(1.0, 0.3, 0.75);
uniform vec3 neon_b : source_color = vec3(0.25, 0.85, 1.0);
uniform vec2 center = vec2(0.0, -24.0);

varying vec3 world_pos;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 p = world_pos.xz - center;
	float r = length(p);
	float ring = 1.0 - smoothstep(0.0, 0.05, 0.5 - abs(fract(r / 3.5 - TIME * 0.2) - 0.5));
	float a = atan(p.y, p.x) / TAU;
	float spoke = 1.0 - smoothstep(0.0, 0.012, 0.5 - abs(fract(a * 16.0 + TIME * 0.02) - 0.5));
	float fade = 1.0 - smoothstep(14.0, 40.0, r);
	vec3 neon = mix(neon_a, neon_b, 0.5 + 0.5 * sin(r * 0.25 - TIME * 1.2));
	ALBEDO = base_color;
	ROUGHNESS = 0.55;
	SPECULAR = 0.25;
	METALLIC = 0.0;
	EMISSION = neon * (ring * 2.0 + spoke * 0.6) * fade;
}
