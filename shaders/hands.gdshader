// First-person arms, drawn in the world's pass with their depth squeezed in front of
// everything (viewmodel.gdshaderinc), so they never clip into walls. Same texel-grid
// sampling as the world (ps2_texel), but `texel_scale` times finer since the hands are
// always a forearm's length from your eyes. The skin and sleeve have a painted texture of
// their own (`painted_px` square, sampled with ps2_texel_free); the watch uses the body atlas. Lit like a PS2 viewmodel: the
// light where you stand (room lamps + ambient, from the level's light probe) shaped by a
// soft key from above, plus spill from your flashlight on whatever faces you; baked AO
// between the fingers. Metal parts (the watch case) add the matcap sheen.
shader_type spatial;
render_mode unshaded, cull_back, depth_draw_opaque, shadows_disabled;

#include "res://shaders/ps2_common.gdshaderinc"
#include "res://shaders/viewmodel.gdshaderinc"

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap, repeat_disable;
uniform vec2 atlas_cells = vec2(128.0, 4.0);
uniform float texel_scale = 2.5;
uniform float painted_px = 0.0;   // > 0: albedo_tex is a painted texture this many px square
// Blood on your arms (Vitals.blood): the painted texture's alpha says how bad things must
// get before each texel is bloody, so it spreads from the wounds as this rises.
uniform float blood = 0.0;
uniform vec3 hand_light = vec3(0.45, 0.42, 0.36);
uniform float spill = 0.32;
uniform float metal = 0.0;
uniform sampler2D matcap_tex : source_color, filter_linear;
uniform vec4 tint : source_color = vec4(1.0);

varying vec2 v_ppm;
varying vec3 v_light;
varying float v_ao;

void vertex() {
	v_ppm = vec2(UV2.y) / texel_scale;   // texel density rides in UV2.y on skinned arms
	vec3 n = normalize((MODELVIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
	float key = max(dot(n, normalize(vec3(-0.25, 0.85, 0.45))), 0.0);
	float facing = max(n.z, 0.0);
	v_light = hand_light * (0.42 + 0.58 * key) + g_flash_color * g_flash_cone.w * spill * facing;
	v_ao = mix(1.0, UV2.x, 0.85);
	POSITION = viewmodel_position(MODELVIEW_MATRIX, PROJECTION_MATRIX, VERTEX);
}

void fragment() {
	vec3 tex;
	if (painted_px > 0.0) {
		vec4 t4 = ps2_texel_free4(albedo_tex, UV, v_ppm, painted_px);
		float b = smoothstep(t4.a - 0.02, t4.a + 0.05, blood);
		vec3 wet = mix(vec3(0.36, 0.04, 0.03), vec3(0.22, 0.07, 0.04), smoothstep(0.0, 0.08, blood - t4.a));
		tex = mix(t4.rgb, wet, b * 0.92);
	} else {
		tex = ps2_texel(albedo_tex, UV, v_ppm, atlas_cells);
	}
	vec3 col = tex * tint.rgb * v_light * v_ao;
	if (metal > 0.5) {
		vec3 r = reflect(-VIEW, NORMAL);
		float m = 2.0 * sqrt(r.x * r.x + r.y * r.y + (r.z + 1.0) * (r.z + 1.0));
		vec3 env = texture(matcap_tex, vec2(r.x / m + 0.5, 0.5 - r.y / m)).rgb;
		col += env * 0.45 * clamp(dot(v_light, vec3(0.3333)), 0.15, 1.2);
	}
	ALBEDO = col;
}
