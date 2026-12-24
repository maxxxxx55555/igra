// The camera of the street draws 70 m. What stands beyond that is folded into the last metres before the far plane, in its true
// order: the horizon keeps its landmark, the fog still sees the real distance, and everything near still covers it.
// The instance also needs an extra cull margin, or it is dropped before it gets here.
vec4 fold_far(vec4 clip, mat4 projection) {
	float a = projection[2][2];
	float b = projection[3][2];
	float reach = b / (CLIP_SPACE_FAR + a);
	float fold = reach * 0.90;
	if (clip.w > fold) {
		float depth = fold + (reach * 0.995 - fold) * (1.0 - fold / clip.w);
		clip.z = (b / depth - a) * clip.w;
	}
	return clip;
}
