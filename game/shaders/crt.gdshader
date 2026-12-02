shader_type canvas_item;
// Zuschaltbarer Bildschirmfilter: Röhrenmonitor (Zeilen, leichte Farbsäume, Vignette)
// und optional die Stege einer 3 x 3 Videowand.

uniform float crt_strength : hint_range(0.0, 1.0) = 0.0;
uniform float grid_strength : hint_range(0.0, 1.0) = 0.0;
uniform float scanlines = 360.0;
uniform vec2 wall_cells = vec2(3.0, 3.0);
uniform float bezel = 0.006;

void fragment() {
	vec2 uv = UV;
	vec3 col = texture(TEXTURE, uv).rgb;
	if (crt_strength > 0.0) {
		float shift = 0.0012 * crt_strength;
		col.r = texture(TEXTURE, uv + vec2(shift, 0.0)).r;
		col.b = texture(TEXTURE, uv - vec2(shift, 0.0)).b;
		vec3 blur = (texture(TEXTURE, uv + vec2(0.0016, 0.0)).rgb + texture(TEXTURE, uv - vec2(0.0016, 0.0)).rgb) * 0.5;
		col = mix(col, max(col, blur), 0.35 * crt_strength);
		float line = 0.5 + 0.5 * sin(uv.y * scanlines * 6.28318);
		col *= mix(1.0, 0.72 + 0.28 * line, crt_strength);
		float mask = 0.92 + 0.08 * sin(uv.x * 1280.0 * 2.0943);
		col *= mix(1.0, mask, crt_strength);
		vec2 v = uv * 2.0 - 1.0;
		col *= mix(1.0, 1.0 - 0.28 * dot(v, v) * dot(v, v), crt_strength);
		col *= 1.0 + 0.30 * crt_strength;
	}
	if (grid_strength > 0.0) {
		vec2 cell = fract(uv * wall_cells);
		vec2 edge = min(cell, 1.0 - cell) / wall_cells;
		float line = 1.0 - step(bezel, min(edge.x * (16.0 / 9.0), edge.y));
		vec2 cv = cell * 2.0 - 1.0;
		col *= mix(1.0, 1.0 - 0.18 * dot(cv, cv), grid_strength);
		col = mix(col, vec3(0.0), line * grid_strength);
	}
	COLOR = vec4(col, 1.0);
}
