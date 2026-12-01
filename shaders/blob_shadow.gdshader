// Blob shadow: a soft dark patch under an object (on a PlaneMesh lying on the floor).
// `inner` > 0 squares it off for boxy things like crates.
shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_back, shadows_disabled;

#include "res://shaders/ps2_common.gdshaderinc"

uniform float strength = 0.55;
uniform float inner = 0.0;

varying float v_fade;

void vertex() {
	v_fade = 1.0 - ps2_fog(-(MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).z);
}

void fragment() {
	vec2 p = abs(UV - 0.5) * 2.0;
	vec2 q = max(p - vec2(inner), 0.0) / max(1.0 - inner, 0.001);
	float d = length(q);
	ALBEDO = vec3(0.0);
	ALPHA = (1.0 - smoothstep(0.25, 1.0, d)) * strength * v_fade;
}
