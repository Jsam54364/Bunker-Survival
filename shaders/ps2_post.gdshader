// Upscale filter for the 448-line frame. "Sharp bilinear": each source pixel is blown up
// as a crisp block with only its edges smoothed, so the pixel art stays sharp at a
// non-integer scale without shimmering. With `composite` on: a subtle composite-video look
// on top (slightly soft luma, chroma smeared right) and faint scanlines.
//
// Your body shows here too (Vitals, set by main every frame): colour draining (hurt,
// parched, sick), blur (badly hurt, nodding off), darkness closing in from the edges
// (choking, near death), heavy blinks (exhausted), a slow wobble (radiation sickness), and
// the gas mask when you wear it: the world seen through two round lenses in the dark of
// the rubber, misting up from the edges as the filter clogs (and with each breath), a
// crack across one lens if it's damaged.
shader_type canvas_item;

uniform float composite = 1.0;
uniform vec2 source_size = vec2(640.0, 448.0);
uniform float scanlines = 0.14;
uniform float softness = 0.5;
uniform float bleed = 0.55;
uniform vec2 screen_size = vec2(2400.0, 1080.0);

uniform float desat = 0.0;
uniform float blur = 0.0;
uniform float dark = 0.0;
uniform float lids = 0.0;        // 0 open .. 1 shut
uniform float wobble = 0.0;
uniform float mask = 0.0;        // 0 off .. 1 on (fades)
uniform float mask_fog = 0.0;
uniform float mask_crack = 0.0;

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

float lens(vec2 p, vec2 c, vec2 r) {
	return length((p - c) / r);
}

void fragment() {
	vec2 suv = UV;
	if (wobble > 0.001) {
		suv += vec2(sin(TIME * 0.9 + UV.y * 7.0), cos(TIME * 0.7 + UV.x * 5.0)) * wobble * 0.006;
	}
	vec2 uv = sharp_uv(suv);
	vec3 c = texture(TEXTURE, uv).rgb;
	if (blur > 0.01) {
		vec3 acc = c;
		for (int i = 0; i < 8; i++) {
			float a = float(i) * 0.785398 + TIME * 0.3;
			acc += texture(TEXTURE, uv + vec2(cos(a), sin(a)) * blur * 3.5 / source_size).rgb;
		}
		c = acc / 9.0;
	}
	if (composite > 0.5) {
		vec2 px = vec2(1.0 / source_size.x, 0.0);
		vec3 l1 = texture(TEXTURE, uv - px).rgb;
		vec3 r1 = texture(TEXTURE, uv + px).rgb;
		vec3 l2 = texture(TEXTURE, uv - px * 2.0).rgb;
		vec3 soft = mix(c, (l1 + c * 2.0 + r1) * 0.25, softness);
		vec3 smear = (c + l1 + l2) * 0.3333;
		vec3 y = TO_YIQ * soft;
		vec3 iq = TO_YIQ * mix(soft, smear, bleed);
		c = TO_RGB * vec3(y.x, iq.y, iq.z);
		float s = sin(UV.y * source_size.y * 3.14159265);
		c *= (1.0 - scanlines) + scanlines * 1.6 * s * s;
	}
	float aspect = screen_size.x / max(screen_size.y, 1.0);
	vec2 p = vec2((UV.x - 0.5) * aspect, UV.y - 0.5);
	if (desat > 0.001) {
		float l = dot(c, vec3(0.3, 0.59, 0.11));
		c = mix(c, vec3(l) * vec3(1.02, 1.0, 0.96), desat);
	}
	if (dark > 0.001) {
		float d = length(p * vec2(0.8, 1.0));
		c *= 1.0 - dark * smoothstep(0.75 - dark * 0.55, 0.95 - dark * 0.45, d);
	}
	if (mask > 0.001) {
		// Two big lenses meeting over the nose, the rubber dark round them and in a wedge
		// over the nose and voicemitter below.
		vec2 cl = vec2(-0.26, -0.03);
		vec2 cr = vec2(0.26, -0.03);
		vec2 r = vec2(0.5, 0.56);
		float el = lens(p, cl, r);
		float er = lens(p, cr, r);
		float e = min(el, er);
		float nose = (1.0 - smoothstep(0.0, 0.03, abs(p.x) - max(0.0, p.y - 0.24) * 0.4)) * smoothstep(0.22, 0.3, p.y);
		float inside = (1.0 - smoothstep(0.92, 1.0, e)) * (1.0 - nose);
		float fog = mask_fog * (0.25 + 0.75 * smoothstep(0.35, 1.0, e));
		vec3 through = mix(c, vec3(0.62, 0.64, 0.6) * (0.35 + 0.65 * dot(c, vec3(0.33))) + c * 0.3, clamp(fog, 0.0, 0.85));
		float crack = 0.0;
		if (mask_crack > 0.01) {
			vec2 q = p - cr - vec2(0.08, -0.05);
			float l1 = abs(q.y - q.x * 0.6 - 0.05) + step(0.0, -q.x - 0.2) * 9.0;
			float l2 = abs(q.y + q.x * 1.4 + 0.02) + step(0.25, abs(q.x)) * 9.0;
			float l3 = abs(q.x * 0.3 + q.y * 0.95 - 0.12) + step(0.0, q.x) * 9.0;
			crack = (1.0 - smoothstep(0.0, 0.004, min(l1, min(l2, l3)))) * step(er, 1.0) * mask_crack;
		}
		through = mix(through, vec3(0.85, 0.88, 0.85), crack * 0.7);
		float rim = smoothstep(0.86, 1.0, e) * (1.0 - smoothstep(1.0, 1.1, e));
		vec3 rubber = vec3(0.025, 0.024, 0.022) + vec3(0.035) * rim;
		c = mix(c, mix(rubber, through, inside), mask);
	}
	if (lids > 0.001) {
		float top = smoothstep(lids * 0.62 - 0.08, lids * 0.62, UV.y + (p.x * p.x) * 0.12);
		float bottom = smoothstep(lids * 0.5 - 0.06, lids * 0.5, 1.0 - UV.y + (p.x * p.x) * 0.08);
		c *= top * bottom;
	}
	COLOR = vec4(clamp(c, 0.0, 1.0), 1.0);
}
