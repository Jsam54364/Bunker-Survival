// Upscale filter for the 448-line frame. "Sharp bilinear": each source pixel is blown up
// as a crisp block with only its edges smoothed, so the pixel art stays sharp at a
// non-integer scale without shimmering. With `composite` on: a subtle composite-video look
// on top (slightly soft luma, chroma smeared right) and faint scanlines.
// Your arms are rendered separately (hands_tex, transparent) and laid over the world here,
// before the composite look, so both get the same treatment.
shader_type canvas_item;

uniform float composite = 1.0;
uniform vec2 source_size = vec2(640.0, 448.0);
uniform float scanlines = 0.14;
uniform float softness = 0.5;
uniform float bleed = 0.55;
uniform vec2 screen_size = vec2(2400.0, 1080.0);
uniform sampler2D hands_tex : filter_linear;

vec3 frame(sampler2D world, vec2 uv) {
	vec4 h = texture(hands_tex, uv);
	return mix(texture(world, uv).rgb, h.rgb, h.a);
}

vec2 sharp_uv(vec2 uv) {
	vec2 texel = uv * source_size;
	vec2 scale = max(screen_size / source_size, vec2(1.0));
	vec2 region = vec2(0.5) - vec2(0.5) / scale;
	vec2 f = fract(texel) - 0.5;
	vec2 off = (f - clamp(f, -region, region)) * scale + 0.5;
	return (floor(texel) + off) / source_size;
}

const mat3 TO_YIQ = mat3(vec3(0.299, 0.596, 0.211), vec3(0.587, -0.274, -0.523), vec3(0.114, -0.322, 0.312));
const mat3 TO_RGB = mat3(vec3(1.0, 1.0, 1.0), vec3(0.956, -0.272, -1.106), vec3(0.621, -0.647, 1.703));

void fragment() {
	vec2 uv = sharp_uv(UV);
	vec3 c = frame(TEXTURE, uv);
	if (composite > 0.5) {
		vec2 px = vec2(1.0 / source_size.x, 0.0);
		vec3 l1 = frame(TEXTURE, uv - px);
		vec3 r1 = frame(TEXTURE, uv + px);
		vec3 l2 = frame(TEXTURE, uv - px * 2.0);
		vec3 soft = mix(c, (l1 + c * 2.0 + r1) * 0.25, softness);
		vec3 smear = (c + l1 + l2) * 0.3333;
		vec3 y = TO_YIQ * soft;
		vec3 iq = TO_YIQ * mix(soft, smear, bleed);
		c = TO_RGB * vec3(y.x, iq.y, iq.z);
		float s = sin(UV.y * source_size.y * 3.14159265);
		c *= (1.0 - scanlines) + scanlines * 1.6 * s * s;
	}
	COLOR = vec4(clamp(c, 0.0, 1.0), 1.0);
}
