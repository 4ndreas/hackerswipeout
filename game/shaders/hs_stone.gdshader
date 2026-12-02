shader_type spatial;
// Verwitterter Stein der Highscore-Szene: fleckig, mit dunklen Laufspuren an senkrechten Flächen.
// Die Maserung hängt an Weltkoordinaten, deshalb braucht kein Körper eigene UVs.
// flutes > 0 macht aus einem Zylinder eine kannelierte Säule.
render_mode diffuse_lambert, specular_disabled;

uniform vec3 base_color : source_color = vec3(0.50, 0.50, 0.53);
uniform vec3 stain_color : source_color = vec3(0.07, 0.07, 0.10);
uniform float streaks : hint_range(0.0, 1.0) = 0.6;
uniform float flutes = 0.0;
uniform float tex_scale = 1.0;
uniform float seed = 0.0;

varying vec3 v_wpos;
varying vec3 v_wnrm;
varying vec3 v_lpos;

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
	for (int i = 0; i < 4; i++) {
		s += a * hs_noise(p);
		p = p * 2.03 + vec2(17.1, 9.7);
		a *= 0.5;
	}
	return s;
}

void vertex() {
	v_lpos = VERTEX;
	v_wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_wnrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	vec3 an = abs(v_wnrm);
	vec2 p;
	float wall = 1.0;
	float groove = 0.0;
	if (flutes > 0.5) {
		float ang = atan(v_lpos.z, v_lpos.x);
		p = vec2(ang * 3.0, v_wpos.y);
		groove = pow(0.5 + 0.5 * cos(ang * flutes), 1.5);
	} else if (an.y > 0.6) {
		p = v_wpos.xz;
		wall = 0.0;
	} else if (an.x > an.z) {
		p = v_wpos.zy;
	} else {
		p = v_wpos.xy;
	}
	p = p * tex_scale + vec2(seed * 7.3, seed * 3.1);
	float blot = hs_fbm(p * 0.55 + 3.0);
	float streak = hs_fbm(vec2(p.x * 2.2, p.y * 0.22) + 11.0);
	float grain = hs_noise(p * 9.0);
	float patch = hs_fbm(p * 0.21 + 23.0);
	vec3 col = base_color * (0.58 + 0.84 * blot) * (0.90 + 0.20 * grain);
	col = mix(col, stain_color, smoothstep(0.52, 0.78, patch) * 0.45 * streaks);
	float st = smoothstep(0.42, 0.66, streak) * streaks * wall;
	col = mix(col, stain_color, st * 0.85);
	col = mix(col, stain_color, groove * 0.7);
	ALBEDO = col;
	ROUGHNESS = 1.0;
}
