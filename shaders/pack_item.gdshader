// Things in your pack (the backpack view's own little world): the kit atlas as it is,
// nearest-filtered, lit by a lamp over your shoulder.
shader_type spatial;
render_mode unshaded, cull_back;

uniform sampler2D atlas : source_color, filter_nearest_mipmap, repeat_disable;
uniform float lift = 0.0;   // brighten (the one under your finger)

void fragment() {
	vec3 col = texture(atlas, UV).rgb;
	vec3 l = normalize(vec3(-0.35, 0.8, 0.45));
	float d = max(dot(NORMAL, (VIEW_MATRIX * vec4(l, 0.0)).xyz), 0.0);
	ALBEDO = col * (0.45 + 0.75 * d) * (1.0 + lift);
}
