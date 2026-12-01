// Self-lit parts (bulbs, indicator lamps). Brightness follows `power`, fades into fog.
shader_type spatial;
render_mode unshaded, cull_back, depth_draw_opaque, shadows_disabled;

#include "res://shaders/ps2_common.gdshaderinc"

uniform vec4 color : source_color = vec4(1.0, 0.86, 0.62, 1.0);
uniform vec4 off_color : source_color = vec4(0.09, 0.08, 0.07, 1.0);
uniform float power = 1.0;

varying float v_fog;

void vertex() {
	v_fog = ps2_fog(-(MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).z);
}

void fragment() {
	ALBEDO = mix(mix(off_color.rgb, color.rgb, clamp(power, 0.0, 1.0)), g_fog_color, v_fog);
}
