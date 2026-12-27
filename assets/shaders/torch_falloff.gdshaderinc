// The shared film grade still includes this interface. A constant zero lets
// the shader compiler eliminate its entire legacy branch on every tier.
const float torch_dim = 0.0;
float torch_loss(vec2 uv, vec2 pixel) { return 0.0; }
float torch_sky(vec2 uv) { return 0.0; }
