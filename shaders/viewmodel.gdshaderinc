// Your arms (and what's on them) are drawn in the world's own pass as children of the
// camera, not in a viewport of their own: no second render target, nothing to composite.
// So that they never sink into a wall you stand against, their depth is squeezed into the
// first few centimetres past the camera's near plane while their image stays where it is:
// they always draw over the world and still hide each other correctly.
//
// Call viewmodel_vertex() at the end of vertex(). Works with any projection convention
// (the depth is that of a nearer point, run through the same projection).

const float VM_NEAR = 0.05;      // the player camera's near plane (scripts/player/player.gd)
const float VM_SQUEEZE = 0.04;   // a metre of arm depth takes this much real depth

vec4 viewmodel_position(mat4 modelview, mat4 projection, vec3 vertex) {
	vec4 v = modelview * vec4(vertex, 1.0);
	vec4 clip = projection * v;
	float d = max(-v.z, 0.0);
	vec4 near = projection * vec4(v.xy, -(VM_NEAR * 1.02 + d * VM_SQUEEZE), 1.0);
	clip.z = near.z / near.w * clip.w;
	return clip;
}
