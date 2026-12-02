shader_type spatial;
// Grundmaterial für alle 3D-Objekte: unbeleuchtet, harte Zweiton-Schattierung aus der Flächennormale,
// Distanznebel in Himmelsfarbe, optional PS1-artiges Vertex-Snapping und affine Texturen.
render_mode unshaded, cull_disabled;

uniform sampler2D albedo_tex : source_color, hint_default_white, filter_nearest, repeat_enable;
uniform vec4 tint : source_color = vec4(1.0);
uniform vec3 shadow_tint : source_color = vec3(0.10, 0.02, 0.08);
uniform float shade_strength : hint_range(0.0, 1.0) = 0.85;
uniform float emission : hint_range(0.0, 4.0) = 0.0;
uniform float fog_amount : hint_range(0.0, 1.0) = 1.0;
uniform vec2 uv_scale = vec2(1.0);
uniform vec2 uv_scroll = vec2(0.0);
uniform float flash : hint_range(0.0, 1.0) = 0.0;

global uniform float retro_snap;
global uniform float retro_affine;
global uniform vec4 world_fog_color;
global uniform float world_fog_start;
global uniform float world_fog_end;
global uniform vec3 world_light_dir;

varying float v_w;
varying float v_shade;
varying float v_fog;
varying vec2 v_uv_affine;

void vertex() {
	vec3 world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	float ndl = dot(world_normal, normalize(world_light_dir));
	v_shade = smoothstep(-0.15, 0.35, ndl);

	vec4 view_pos = MODELVIEW_MATRIX * vec4(VERTEX, 1.0);
	float dist = length(view_pos.xyz);
	v_fog = clamp((dist - world_fog_start) / max(world_fog_end - world_fog_start, 1.0), 0.0, 1.0);

	vec4 clip = PROJECTION_MATRIX * view_pos;
	if (retro_snap > 0.5 && clip.w > 0.0) {
		vec2 grid = vec2(320.0, 180.0);
		vec3 ndc = clip.xyz / clip.w;
		ndc.xy = floor(ndc.xy * grid + 0.5) / grid;
		clip.xyz = ndc * clip.w;
	}
	POSITION = clip;
	v_w = max(clip.w, 0.0001);
	v_uv_affine = (UV * uv_scale + uv_scroll * TIME) * v_w;
}

void fragment() {
	vec2 uv = UV * uv_scale + uv_scroll * TIME;
	if (retro_affine > 0.5) {
		uv = v_uv_affine / v_w;
	}
	vec4 tex = texture(albedo_tex, uv);
	vec3 base = tex.rgb * tint.rgb * COLOR.rgb;
	vec3 shaded = mix(base * shadow_tint * 2.0 + shadow_tint * 0.25, base, mix(1.0, v_shade, shade_strength));
	shaded += base * emission;
	shaded = mix(shaded, vec3(1.0), flash);
	shaded = mix(shaded, world_fog_color.rgb, v_fog * fog_amount);
	ALBEDO = shaded;
}
