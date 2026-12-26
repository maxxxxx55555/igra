// The torch dims from the middle of the picture to black: one long slope that ends where the beam does. post_process_overlay.gd sets it.
uniform float torch_dim = 0.0;
uniform float torch_rim = 0.5; // where the beam ends, in picture heights from the middle
uniform vec2 torch_look = vec2(0.0, 0.7); // how high the middle of the picture looks, and how much higher its top edge does

// How much of the light to take. Past the rim there is no beam, so a lit window or a pair of eyes out there is let through.
float torch_loss(vec2 uv, vec2 pixel) {
	float reach = length((uv - 0.5) * vec2(pixel.y / pixel.x, 1.0)) / torch_rim;
	return torch_dim * (smoothstep(0.12, 0.98, reach) - smoothstep(1.16, 1.42, reach));
}

// 0 on the ground, 1 where the sky is.
float torch_sky(vec2 uv) {
	return smoothstep(-0.04, 0.14, torch_look.x + torch_look.y * (1.0 - 2.0 * uv.y));
}
