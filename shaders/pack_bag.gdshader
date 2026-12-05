// The inside of your backpack: olive canvas, a coarse weave, darker down the seams and
// towards the bottom corners.
shader_type spatial;
render_mode unshaded, cull_disabled;

varying vec3 v_pos;

void vertex() {
	v_pos = VERTEX;
}

void fragment() {
	vec2 p = (abs(NORMAL.y) > 0.5 ? v_pos.xz : (abs(NORMAL.x) > 0.5 ? v_pos.zy : v_pos.xy)) * 180.0;
	float weave = 0.5 + 0.5 * sin(p.x) * sin(p.y);
	vec3 col = vec3(0.24, 0.25, 0.16) * (0.85 + 0.2 * weave);
	float grime = fract(sin(dot(floor(p * 0.08), vec2(12.9898, 78.233))) * 43758.5453);
	col *= 0.9 + 0.15 * grime;
	float seam = smoothstep(0.004, 0.0, min(abs(v_pos.x) - 0.27, abs(v_pos.z) - 0.18) + 0.006);
	col *= 1.0 - 0.25 * seam;
	ALBEDO = col * (0.55 + 0.45 * clamp(v_pos.y * 6.0 + 0.4, 0.0, 1.0));
}
