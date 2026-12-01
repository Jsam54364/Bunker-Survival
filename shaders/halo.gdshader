// Soft bloom for bright light sources: an additive camera-facing glow sprite, the way PS2
// games did it. Pulled toward the camera so it doesn't cut into the ceiling or wall
// behind it. Scale the node to size the glow.
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled;

#include "res://shaders/ps2_common.gdshaderinc"

uniform vec4 color : source_color = vec4(1.0, 0.82, 0.55, 1.0);
uniform float intensity = 1.0;
uniform float pull = 0.3;

varying float v_fade;

void vertex() {
	vec4 center = VIEW_MATRIX * vec4(MODEL_MATRIX[3].xyz, 1.0);
	float scale = length(MODEL_MATRIX[0].xyz);
	vec3 to_cam = normalize(-center.xyz);
	vec4 p = center + vec4(VERTEX.xy * scale, 0.0, 0.0) + vec4(to_cam * min(pull, -center.z * 0.5), 0.0);
	POSITION = PROJECTION_MATRIX * p;
	v_fade = 1.0 - ps2_fog(-center.z);
}

void fragment() {
	float d = length(UV - 0.5) * 2.0;
	float g = pow(clamp(1.0 - d, 0.0, 1.0), 2.4) * 0.55 + exp(-d * d * 40.0) * 0.5;
	ALBEDO = color.rgb * (g * intensity * v_fade);
	ALPHA = 1.0;
}
