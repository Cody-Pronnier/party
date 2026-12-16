shader_type spatial;
// Teinte une pièce d'un héros KayKit (cape, chapeau) à la couleur du joueur, en gardant les
// nuances de la texture d'origine.

uniform sampler2D albedo_texture : source_color, filter_linear_mipmap;
uniform vec3 tint : source_color = vec3(1.0);
uniform float strength : hint_range(0.0, 1.0) = 0.85;

void fragment() {
	vec3 base = texture(albedo_texture, UV).rgb;
	float luminance = dot(base, vec3(0.299, 0.587, 0.114));
	vec3 dyed = tint * (0.45 + luminance * 1.1);
	ALBEDO = mix(base, dyed, strength);
	ROUGHNESS = 0.8;
}
