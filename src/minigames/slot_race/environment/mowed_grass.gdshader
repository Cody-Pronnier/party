shader_type spatial;
// Pelouse tondue en bandes, comme autour d'un vrai circuit.

uniform vec3 light_green : source_color = vec3(0.47, 0.73, 0.34);
uniform vec3 dark_green : source_color = vec3(0.39, 0.64, 0.29);
uniform float stripe = 4.0;

varying vec3 world_pos;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453);
}

void fragment() {
	float band = step(0.5, fract(world_pos.x / (stripe * 2.0)));
	vec3 col = mix(light_green, dark_green, band);
	col *= 0.96 + 0.08 * hash(floor(world_pos.xz * 3.0));
	ALBEDO = col;
	ROUGHNESS = 0.95;
}
