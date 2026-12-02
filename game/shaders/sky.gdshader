shader_type sky;
// Roter Himmel mit dunklen Wolkenschlieren wie in der Filmsequenz.

uniform vec3 top_color : source_color = vec3(0.30, 0.0, 0.03);
uniform vec3 horizon_color : source_color = vec3(0.86, 0.09, 0.10);
uniform vec3 bottom_color : source_color = vec3(0.10, 0.0, 0.03);
uniform vec3 cloud_color : source_color = vec3(0.16, 0.0, 0.03);
uniform sampler2D noise_tex : repeat_enable, filter_linear;
uniform float cloud_cover : hint_range(0.0, 1.0) = 0.5;

void sky() {
	vec3 d = normalize(EYEDIR);
	float h = d.y;
	vec3 col;
	if (h >= 0.0) {
		col = mix(horizon_color, top_color, pow(clamp(h, 0.0, 1.0), 0.55));
		vec2 uv = d.xz / (h + 0.18);
		float n = texture(noise_tex, uv * vec2(0.035, 0.11) + vec2(TIME * 0.0015, 0.0)).r;
		float n2 = texture(noise_tex, uv * vec2(0.09, 0.3) + vec2(-TIME * 0.001, 0.3)).r;
		float c = smoothstep(1.0 - cloud_cover, 1.0 - cloud_cover + 0.22, n * 0.7 + n2 * 0.3);
		c *= smoothstep(0.0, 0.12, h);
		col = mix(col, cloud_color, c * 0.8);
	} else {
		col = mix(horizon_color, bottom_color, pow(clamp(-h, 0.0, 1.0), 0.35));
	}
	COLOR = col;
}
