shader_type spatial;
// Selbstleuchtende, additive Flächen: Laser, Geschosse, Explosionen, Energiefelder.
render_mode unshaded, blend_add, cull_disabled, depth_draw_never;

uniform vec4 color : source_color = vec4(1.0);
uniform float intensity = 1.0;
uniform float soft_edge : hint_range(0.0, 1.0) = 0.0;
uniform float stripes = 0.0;
uniform float alpha = 1.0;

void fragment() {
	float a = alpha;
	if (soft_edge > 0.0) {
		vec2 c = UV * 2.0 - 1.0;
		a *= clamp(1.0 - dot(c, c), 0.0, 1.0);
	}
	if (stripes > 0.0) {
		a *= 0.55 + 0.45 * step(0.5, fract(UV.y * stripes + TIME * 1.5));
	}
	ALBEDO = color.rgb * intensity * a * COLOR.rgb;
	ALPHA = a;
}
