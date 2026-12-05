// Shared PS2-style lighting for every world material.
//
// Light comes from three places:
//   1. Baked lamp light, baked when a level is built. Vertex colour rgb = light from the
//      vertex's main light group at half scale (0.5 means 1.0, the PS2's 2x overbright),
//      a = ambient occlusion. UV2.x = that group's id; UV2.y = a second group's id plus
//      its light in the fraction (half scale, warm lamp tint). Each of 8 groups has its
//      own power, so a room's lights can switch off while light spilling through a door
//      from the next room stays on.
//   2. g_ambient: a little light everywhere, scaled by AO.
//   3. The player's flashlight, the only dynamic light: distance and N.L per vertex,
//      cone shape per pixel so the beam edge stays round on big polygons.
// Fog is linear with view depth, computed per vertex, and works in the Compatibility renderer.
//
// Textures: every surface shows the same size of pixel in the world, g_texel_density
// texels per metre, whatever size of atlas region its UVs were stretched over. Each vertex
// carries its atlas pixels per metre along u and v (CUSTOM0.xy, worked out from the mesh
// when the kit loads); ps2_texel() snaps the lookup to a grid of that many atlas pixels
// per texel, anchored at the atlas cell's corner, takes the mip level that averages one
// texel, and posterises it with an ordered dither on the same grid.

global uniform vec3 g_fog_color;
global uniform vec2 g_fog_range;     // start, end (metres)
global uniform vec3 g_ambient;
global uniform float g_lamp_power;   // master power for all lamps (the generator)
global uniform vec4 g_group_power_a; // light groups 0-3: 0..1 (switches, flicker)
global uniform vec4 g_group_power_b; // light groups 4-7
global uniform vec3 g_lamp_tint;     // colour of second-group (spill) light
global uniform vec3 g_flash_pos;
global uniform vec3 g_flash_dir;
global uniform vec4 g_flash_cone;    // cos(outer), cos(inner), range, intensity (0 = off)
global uniform vec3 g_flash_color;
global uniform float g_texel_density; // texels per metre on every surface

const float ATLAS_PX = 1024.0;
const float CELL_PX = 256.0;
const float GUTTER_PX = 8.0;
const float TEXEL_LEVELS = 22.0;      // posterise to this many steps per channel
const float BAYER4[16] = float[](0.0, 8.0, 2.0, 10.0, 12.0, 4.0, 14.0, 6.0,
	3.0, 11.0, 1.0, 9.0, 15.0, 7.0, 13.0, 5.0);

// cells = (cell size, gutter) of the atlas grid in pixels: (256, 8) or (128, 4).
vec3 ps2_texel(sampler2D tex, vec2 uv, vec2 ppm, vec2 cells) {
	vec2 px = uv * ATLAS_PX;
	vec2 b = max(ppm / g_texel_density, vec2(1.0));        // atlas pixels per texel
	vec2 o = floor(px / cells.x) * cells.x + cells.y;      // this cell's corner
	vec2 idx = floor((px - o) / b);
	// One texel's average, unless the surface is so far off that the mip chain
	// should take over (more texels than screen pixels).
	vec2 dx = dFdx(px);
	vec2 dy = dFdy(px);
	float screen_lod = 0.5 * log2(max(max(dot(dx, dx), dot(dy, dy)), 1e-6));
	float lod = clamp(max(log2(max(b.x, b.y)) - 0.5, screen_lod), 0.0, log2(cells.y) + 1.0);
	float half_fp = 0.5 * exp2(floor(lod + 0.5));
	vec2 c = clamp(o + (idx + 0.5) * b, o + half_fp, o + (cells.x - 2.0 * cells.y) - half_fp);
	vec3 col = textureLod(tex, c / ATLAS_PX, lod).rgb;
	ivec2 bi = ivec2(mod(idx, 4.0));
	float d = BAYER4[bi.y * 4 + bi.x] / 16.0 - 0.47;
	return floor(col * TEXEL_LEVELS + 0.5 + d * 0.9) / TEXEL_LEVELS;
}

// The same for a texture of its own, mapped once (`size` pixels square): the grid starts
// at its corner and the islands are padded, so there are no cells to stay inside.
vec4 ps2_texel_free4(sampler2D tex, vec2 uv, vec2 ppm, float size) {
	vec2 px = uv * size;
	vec2 b = max(ppm / g_texel_density, vec2(1.0));
	vec2 idx = floor(px / b);
	vec2 dx = dFdx(px);
	vec2 dy = dFdy(px);
	float screen_lod = 0.5 * log2(max(max(dot(dx, dx), dot(dy, dy)), 1e-6));
	float lod = clamp(max(log2(max(b.x, b.y)) - 0.5, screen_lod), 0.0, 3.0);
	vec4 col = textureLod(tex, (idx + 0.5) * b / size, lod);
	ivec2 bi = ivec2(mod(idx, 4.0));
	float d = BAYER4[bi.y * 4 + bi.x] / 16.0 - 0.47;
	return vec4(floor(col.rgb * TEXEL_LEVELS + 0.5 + d * 0.9) / TEXEL_LEVELS, col.a);
}

vec3 ps2_texel_free(sampler2D tex, vec2 uv, vec2 ppm, float size) {
	return ps2_texel_free4(tex, uv, ppm, size).rgb;
}

float ps2_group_power(float id) {
	float k = floor(id + 0.5);
	vec4 v = k < 3.5 ? g_group_power_a : g_group_power_b;
	float j = k < 3.5 ? k : k - 4.0;
	vec4 pick = vec4(1.0) - step(vec4(0.5), abs(vec4(j) - vec4(0.0, 1.0, 2.0, 3.0)));
	return dot(v, pick);
}

vec3 ps2_baked(vec4 vcol, vec2 uv2) {
	float id_b = floor(uv2.y);
	vec3 lamps = vcol.rgb * (2.0 * ps2_group_power(uv2.x))
		+ g_lamp_tint * (fract(uv2.y) * 2.0 * ps2_group_power(id_b));
	return (g_ambient + lamps * g_lamp_power) * vcol.a;
}

float ps2_flash_vertex(vec3 wpos, vec3 wn) {
	vec3 to_l = g_flash_pos - wpos;
	float d = length(to_l);
	float ndl = max(dot(wn, to_l / max(d, 0.0001)), 0.0);
	float k = clamp(1.0 - d / g_flash_cone.z, 0.0, 1.0);
	return ndl * k * k * g_flash_cone.w;
}

float ps2_flash_cone(vec3 wpos) {
	float c = dot(normalize(wpos - g_flash_pos), g_flash_dir);
	float t = clamp((c - g_flash_cone.x) / max(g_flash_cone.y - g_flash_cone.x, 0.0001), 0.0, 1.0);
	float cone = t * t * (3.0 - 2.0 * t);
	cone = mix(cone, sqrt(cone), 0.35);                  // soft shoulder, hot centre
	float ring = exp(-pow((t - 0.45) * 5.0, 2.0)) * 0.15; // cheap reflector ring
	float spill = smoothstep(g_flash_cone.x - 0.15, g_flash_cone.x, c) * 0.05;
	return cone * (0.85 + ring) + spill;
}

float ps2_fog(float view_depth) {
	return clamp((view_depth - g_fog_range.x) / (g_fog_range.y - g_fog_range.x), 0.0, 1.0);
}
