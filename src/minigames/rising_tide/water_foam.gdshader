shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never;
// Bande verticale face à la caméra : crête d'écume ondulante au-dessus de l'eau.

uniform vec4 foam_color : source_color = vec4(0.92, 0.98, 1.0, 0.95);
uniform vec4 water_color : source_color = vec4(0.15, 0.55, 0.9, 0.72);

void fragment() {
	float x = UV.x * 60.0;
	float crest = 0.35 + 0.12 * sin(x * 1.7 + TIME * 3.0) + 0.06 * sin(x * 0.9 - TIME * 2.1);
	if (UV.y < crest) {
		discard;
	}
	float depth = smoothstep(crest, crest + 0.35, UV.y);
	ALBEDO = mix(foam_color.rgb, water_color.rgb, depth);
	ALPHA = mix(foam_color.a, water_color.a, depth);
}
