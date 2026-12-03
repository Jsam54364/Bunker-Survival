// Default world material: hard-edged (nearest, mipmapped) texels x (baked light +
// flashlight), then fog.
shader_type spatial;
render_mode unshaded, cull_back, depth_draw_opaque, shadows_disabled;

#include "res://shaders/ps2_common.gdshaderinc"

uniform sampler2D albedo_tex : source_color, filter_nearest_mipmap, repeat_enable;
uniform vec4 tint : source_color = vec4(1.0);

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
	ALBEDO = mix(tex * light, g_fog_color, v_fog);
}
