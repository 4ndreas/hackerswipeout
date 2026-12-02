shader_type sky;
// Himmel der Highscore-Szene: kräftiges Blau, zum Horizont hin hell, weiche Wolkenfelder.
// Alles prozedural, ohne Textur und ohne TIME (der Himmel muss nur einmal berechnet werden).

uniform vec3 top_color : source_color = vec3(0.20, 0.42, 0.80);
uniform vec3 mid_color : source_color = vec3(0.40, 0.62, 0.90);
uniform vec3 horizon_color : source_color = vec3(0.78, 0.88, 0.96);
uniform vec3 cloud_color : source_color = vec3(0.96, 0.97, 1.0);
uniform vec3 cloud_shade : source_color = vec3(0.55, 0.66, 0.84);
uniform float cloud_cover : hint_range(0.0, 1.0) = 0.56;

float hs_hash(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float hs_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hs_hash(i), hs_hash(i + vec2(1.0, 0.0)), f.x),
			mix(hs_hash(i + vec2(0.0, 1.0)), hs_hash(i + vec2(1.0, 1.0)), f.x), f.y);
}

float hs_fbm(vec2 p) {
	float a = 0.5;
	float s = 0.0;
	for (int i = 0; i < 5; i++) {
		s += a * hs_noise(p);
		p = p * 2.03 + vec2(17.1, 9.7);
		a *= 0.5;
	}
	return s;
}

void sky() {
	vec3 d = normalize(EYEDIR);
	float h = d.y;
	float up = clamp(h, 0.0, 1.0);
	vec3 col = mix(horizon_color, mid_color, smoothstep(0.0, 0.32, up));
	col = mix(col, top_color, smoothstep(0.25, 0.95, up));
	// Wolkendecke auf einer gedachten Ebene über der Kamera
	vec2 uv = d.xz / (abs(h) + 0.22);
	float n = hs_fbm(uv * vec2(0.75, 1.3) + vec2(4.0, 1.5));
	float c = smoothstep(1.0 - cloud_cover, 1.0 - cloud_cover + 0.30, n);
	float inner = smoothstep(1.0 - cloud_cover + 0.12, 1.0 - cloud_cover + 0.45, n);
	vec3 cloud = mix(cloud_color, cloud_shade, inner * 0.45);
	if (h >= 0.0) {
		col = mix(col, cloud, c * 0.92);
	} else {
		// Unter dem Horizont: Dunst und Wolkenmeer, der Tempel steht hoch oben
		vec3 haze = mix(horizon_color, cloud_shade, smoothstep(0.0, 0.7, -h) * 0.55);
		col = mix(haze, cloud_color, c * 0.5);
	}
	COLOR = col;
}
