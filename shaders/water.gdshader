// Standing water: murky, slightly see-through, lit like the rest of the room (baked vertex
// light + flashlight), with a sphere-mapped sheen broken up by slow ripples.
shader_type spatial;
render_mode unshaded, blend_mix, cull_back, depth_draw_opaque, shadows_disabled;

#include "res://shaders/ps2_common.gdshaderinc"

uniform vec4 water_color : source_color = vec4(0.13, 0.15, 0.1, 0.84);
uniform sampler2D matcap_tex : source_color, filter_linear;
uniform float sheen = 0.55;

varying vec3 v_wpos;
varying vec3 v_baked;
varying float v_flash;
varying float v_fog;

void vertex() {
	v_wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_baked = ps2_baked(COLOR, UV2);
	v_flash = ps2_flash_vertex(v_wpos, vec3(0.0, 1.0, 0.0));
	v_fog = ps2_fog(-(MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).z);
}

void fragment() {
	vec2 w = v_wpos.xz;
	float r1 = sin(w.x * 3.1 + TIME * 0.9) * sin(w.y * 2.7 - TIME * 0.7);
	float r2 = sin((w.x + w.y) * 5.3 - TIME * 1.3);
	vec3 n = normalize(NORMAL + vec3(r1 * 0.07, r2 * 0.05, 0.0));
	vec3 r = reflect(-VIEW, n);
	float m = 2.0 * sqrt(r.x * r.x + r.y * r.y + (r.z + 1.0) * (r.z + 1.0));
	vec3 env = texture(matcap_tex, vec2(r.x / m + 0.5, 0.5 - r.y / m)).rgb;
	vec3 light = v_baked + g_flash_color * (v_flash * ps2_flash_cone(v_wpos));
	float lum = clamp(dot(light, vec3(0.3333)), 0.0, 1.6);
	vec3 col = water_color.rgb * light + env * sheen * lum;
	ALBEDO = mix(col, g_fog_color, v_fog);
	ALPHA = water_color.a;
}
