shader_type spatial;
// Sol de l'arène : grille lumineuse et halo central (sous le lanceur de billes).

uniform vec4 base_color : source_color = vec4(0.10, 0.12, 0.28, 1.0);
uniform vec4 line_color : source_color = vec4(0.35, 0.55, 1.0, 1.0);
uniform vec4 glow_color : source_color = vec4(0.95, 0.55, 1.0, 1.0);
uniform float grid_size = 2.0;
uniform float arena_radius = 10.0;

varying vec3 world_pos;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 g = abs(fract(world_pos.xz / grid_size - 0.5) - 0.5) * grid_size;
	float line = 1.0 - smoothstep(0.02, 0.07, min(g.x, g.y));
	float dist = length(world_pos.xz);
	float center_glow = 1.0 - smoothstep(0.0, 3.5, dist);
	float ring = 1.0 - smoothstep(0.0, 0.12, abs(dist - 3.2));
	float pulse = sin(TIME * 2.0) * 0.25 + 0.75;
	vec3 color = base_color.rgb;
	color = mix(color, line_color.rgb, line * 0.45);
	color += glow_color.rgb * (center_glow * 0.25 + ring * 0.5 * pulse);
	// Bords légèrement assombris.
	color *= mix(1.0, 0.75, smoothstep(arena_radius * 0.5, arena_radius, dist));
	ALBEDO = color;
	EMISSION = line_color.rgb * line * 0.35 + glow_color.rgb * ring * 0.6 * pulse;
	ROUGHNESS = 0.35;
	METALLIC = 0.2;
}
