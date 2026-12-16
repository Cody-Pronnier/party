shader_type canvas_item;
// Fond « arcade cartoon » : rayons de soleil qui tournent lentement, dégradé violet → rose
// et trame de points qui défile en diagonale (plus gros vers le bas).

uniform vec4 color_top : source_color = vec4(0.33, 0.2, 0.86, 1.0);
uniform vec4 color_bottom : source_color = vec4(0.98, 0.36, 0.62, 1.0);
uniform vec2 center = vec2(0.5, 0.3);
uniform float ray_count = 16.0;
uniform float ray_speed = 0.012;
uniform float dot_density = 26.0;

void fragment() {
	float aspect = SCREEN_PIXEL_SIZE.y / SCREEN_PIXEL_SIZE.x;
	vec2 p = UV - center;
	p.x *= aspect;
	vec4 base = mix(color_top, color_bottom, smoothstep(-0.1, 1.15, UV.y));
	// Rayons (bords adoucis pour éviter le crénelage près du centre).
	float angle = atan(p.y, p.x) / 6.28318 + TIME * ray_speed;
	float ray = smoothstep(0.46, 0.54, abs(fract(angle * ray_count) - 0.5) * 2.0);
	base.rgb *= mix(0.9, 1.1, ray);
	// Halo clair au centre, vignette sur les bords.
	float d = length(p);
	base.rgb += vec3(1.0, 0.9, 0.7) * (1.0 - smoothstep(0.0, 0.55, d)) * 0.18;
	base.rgb *= 1.0 - smoothstep(0.6, 1.5, d) * 0.4;
	// Trame de points.
	vec2 grid = vec2(UV.x * aspect, UV.y) * dot_density + vec2(TIME * 0.35, -TIME * 0.35);
	vec2 cell = fract(grid) - 0.5;
	float radius = mix(0.04, 0.3, smoothstep(0.35, 1.0, UV.y));
	float dot_mask = 1.0 - smoothstep(radius - 0.05, radius, length(cell));
	base.rgb = mix(base.rgb, base.rgb * 1.2 + 0.03, dot_mask * 0.5);
	COLOR = base;
}
