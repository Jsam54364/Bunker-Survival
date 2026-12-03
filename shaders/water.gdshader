// Standing water in a flooded room: murky and see-through, drawn on the same world-space
// texel grid as every other surface (g_texel_density), so it reads as chunky pixels too.
// Two drifting ripple layers make a height field per texel; its slope bends a matcap
// sheen and gives sharp flashlight glints. Oily scum drifts on top, the water turns
// opaque at grazing angles, and rings spread out from wherever you're wading (`wake`).
// Lit like the room (baked vertex light) plus the flashlight, then posterised and fogged.
shader_type spatial;
render_mode unshaded, blend_mix, cull_back, depth_draw_opaque, shadows_disabled;

#include "res://shaders/ps2_common.gdshaderinc"

uniform vec4 deep_color : source_color = vec4(0.055, 0.07, 0.05, 1.0);
uniform vec4 crest_color : source_color = vec4(0.2, 0.23, 0.15, 1.0);
uniform vec4 scum_color : source_color = vec4(0.19, 0.18, 0.09, 1.0);
uniform sampler2D matcap_tex : source_color, filter_linear;
uniform float opacity = 0.72;
uniform float sheen = 0.6;
uniform vec4 foam_color : source_color = vec4(0.42, 0.44, 0.34, 1.0);
uniform vec3 wake = vec3(0.0, 0.0, 0.0);   // world x, z of the wader and strength 0..1

varying vec3 v_wpos;
varying vec3 v_baked;
varying float v_fog;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x),
		mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}

float ripples(vec2 w, float t) {
	float h = vnoise(w * 2.1 + vec2(t * 0.19, t * 0.11)) * 0.6
		+ vnoise(w * 4.6 - vec2(t * 0.15, -t * 0.24)) * 0.4;
	float d = distance(w, wake.xy);
	return h + wake.z * sin(d * 24.0 - t * 7.0) * exp(-d * 2.4) * 0.45;
}

void vertex() {
	v_wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_baked = ps2_baked(COLOR, UV2);
	v_fog = ps2_fog(-(MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).z);
}

void fragment() {
	float tx = 1.0 / g_texel_density;
	vec2 cell = floor(v_wpos.xz / tx);
	vec2 w = (cell + 0.5) * tx;              // one value per texel
	float h = ripples(w, TIME);
	float hx = ripples(w + vec2(tx, 0.0), TIME) - h;
	float hz = ripples(w + vec2(0.0, tx), TIME) - h;
	vec3 n = normalize(vec3(-hx * 5.0, 1.0, -hz * 5.0));
	vec3 to_eye = normalize(CAMERA_POSITION_WORLD - v_wpos);
	float fres = pow(1.0 - clamp(to_eye.y, 0.0, 1.0), 3.0);

	vec3 col = mix(deep_color.rgb, crest_color.rgb, clamp((h - 0.35) * 1.6, 0.0, 1.0));
	float crest = smoothstep(0.66, 0.7, h) - smoothstep(0.72, 0.8, h);   // thin pale lines on ripple tops
	col = mix(col, foam_color.rgb, crest * 0.55);
	float scum = smoothstep(0.56, 0.68, vnoise(w * 0.8 + vec2(TIME * 0.012, TIME * 0.007)));
	col = mix(col, scum_color.rgb, scum * 0.7);
	// Posterise the water's own colour on the texel grid, like the textures (before light).
	ivec2 bi = ivec2(mod(cell, 4.0));
	float dth = BAYER4[bi.y * 4 + bi.x] / 16.0 - 0.47;
	col = floor(col * TEXEL_LEVELS + 0.5 + dth * 0.9) / TEXEL_LEVELS;

	// Light: the room's baked light, the flashlight per pixel, a glint where a ripple
	// faces back up the beam, and a matcap sheen.
	vec3 to_l = g_flash_pos - v_wpos;
	float dl = length(to_l);
	vec3 l = to_l / max(dl, 0.0001);
	float k = clamp(1.0 - dl / g_flash_cone.z, 0.0, 1.0);
	float beam = k * k * g_flash_cone.w * ps2_flash_cone(v_wpos);
	vec3 light = v_baked + g_flash_color * beam * max(dot(n, l), 0.0);
	float glint = pow(max(dot(n, normalize(l + to_eye)), 0.0), 90.0) * beam * (1.0 - scum);
	vec3 vn = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz);
	vec3 r = reflect(-VIEW, vn);
	float m = 2.0 * sqrt(r.x * r.x + r.y * r.y + (r.z + 1.0) * (r.z + 1.0));
	vec3 env = texture(matcap_tex, vec2(r.x / m + 0.5, 0.5 - r.y / m)).rgb;
	float lum = clamp(dot(light, vec3(0.3333)), 0.0, 1.6);
	col = col * light * 1.25 + env * sheen * lum * (0.45 + fres) * (1.0 - scum * 0.7) + g_flash_color * glint * 1.8;
	ALBEDO = mix(col, g_fog_color, v_fog);
	ALPHA = mix(opacity, 0.96, fres) + scum * 0.15;
}
