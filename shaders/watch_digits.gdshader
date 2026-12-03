// The watch's day window: two digits in a 3 x 5 pixel font on a paper ground, drawn from a
// bit table (no texture), lit like the hands.
shader_type spatial;
render_mode unshaded, cull_back, shadows_disabled;

#include "res://shaders/viewmodel.gdshaderinc"

uniform vec3 hand_light = vec3(0.45, 0.42, 0.36);
uniform int day = 1;

// Bit (row * 3 + column) of each digit, row 0 at the top, column 0 on the left.
const int FONT[10] = int[](31599, 29850, 29671, 31143, 18925, 31183, 31695, 9511, 31727, 31215);

void vertex() {
	POSITION = viewmodel_position(MODELVIEW_MATRIX, PROJECTION_MATRIX, VERTEX);
}

void fragment() {
	ivec2 p = ivec2(floor(UV * vec2(9.0, 7.0))) - ivec2(1, 1);   // a pixel of margin all round
	int d = p.x < 4 ? (day / 10) % 10 : day % 10;
	int cx = p.x < 4 ? p.x : p.x - 4;
	bool ink = p.x >= 0 && p.x != 3 && p.y >= 0 && p.y < 5 && cx >= 0 && cx < 3
		&& ((FONT[d] >> (p.y * 3 + cx)) & 1) == 1;
	vec3 c = ink ? vec3(0.07, 0.06, 0.05) : vec3(0.9, 0.87, 0.8);
	ALBEDO = c * hand_light * 1.1;
}
