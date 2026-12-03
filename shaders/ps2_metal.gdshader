// Metal and other shiny surfaces: the world material plus a sphere-mapped matcap (the
// PS2-era fake reflection, no normal maps). The reflection is scaled by the light that
// reaches the surface, so metal doesn't glow in the dark.
shader_type spatial;
render_mode unshaded, cull_back, depth_draw_opaque, shadows_disabled;

#include "res://shaders/ps2_common.gdshaderinc"

uniform sampler2D albedo_tex : source_color, filter_nearest_mipmap, repeat_enable;
uniform sampler2D matcap_tex : source_color, filter_linear;
uniform vec4 tint : source_color = vec4(1.0);
uniform float shine = 0.5;

varying vec3 v_wpos;
varying vec3 v_baked;
varying float v_flash;
varying float v_fog;

void vertex() {
	v_wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec3 wn = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	v_baked = ps2_baked(COLOR, UV2);
	v_flash = ps2_flash_vertex(v_wpos, wn);
	v_fog = ps2_fog(-(MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).z);
}

void fragment() {
	vec3 tex = texture(albedo_tex, UV).rgb * tint.rgb;
	vec3 light = v_baked + g_flash_color * (v_flash * ps2_flash_cone(v_wpos));
	vec3 r = reflect(-VIEW, normalize(NORMAL));
	float m = 2.0 * sqrt(r.x * r.x + r.y * r.y + (r.z + 1.0) * (r.z + 1.0));
	vec3 env = texture(matcap_tex, vec2(r.x / m + 0.5, 0.5 - r.y / m)).rgb;
	float lum = clamp(dot(light, vec3(0.3333)), 0.0, 1.6);
	ALBEDO = mix(tex * light + env * shine * lum, g_fog_color, v_fog);
}
