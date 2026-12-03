// Watch hands (dark steel with luminous paint that shows in the dark), the hub, and the
// dosimeter film (glow 0, tinted by `colour`). Lit by the same light probe as the hands.
shader_type spatial;
render_mode unshaded, cull_back, shadows_disabled;

#include "res://shaders/viewmodel.gdshaderinc"

uniform vec3 hand_light = vec3(0.45, 0.42, 0.36);
uniform vec3 colour = vec3(0.84, 0.88, 0.72);
uniform float glow = 0.3;

void vertex() {
	POSITION = viewmodel_position(MODELVIEW_MATRIX, PROJECTION_MATRIX, VERTEX);
}

void fragment() {
	float dark = clamp(1.0 - dot(hand_light, vec3(0.3333)) * 2.5, 0.0, 1.0);
	ALBEDO = colour * hand_light * 1.1 + vec3(0.55, 1.0, 0.7) * glow * dark;
}
