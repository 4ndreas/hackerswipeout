shader_type spatial;
// Blockbuchstaben der Highscore-Szene: helle Stirnfläche, dunkle Flanken wie im Film.
// Die Stirnfläche leuchtet etwas von selbst, damit die Zeile auch im Schatten lesbar bleibt.
render_mode diffuse_lambert, specular_disabled;

uniform vec3 face_color : source_color = vec3(0.95, 0.45, 0.20);
uniform vec3 side_color : source_color = vec3(0.22, 0.09, 0.05);
uniform float glow : hint_range(0.0, 1.0) = 0.3;
uniform float flash : hint_range(0.0, 1.0) = 0.0;

varying float v_side;

void vertex() {
	// TextMesh: Stirn- und Rückseite haben die Normale +Z oder -Z, die Flanken liegen in der XY-Ebene
	v_side = 1.0 - step(0.5, abs(NORMAL.z));
}

void fragment() {
	float side = step(0.5, v_side);
	vec3 col = mix(face_color, side_color, side);
	col = mix(col, vec3(1.0, 0.96, 0.82), flash * (1.0 - side * 0.5));
	ALBEDO = col * (1.0 - glow * (1.0 - side));
	EMISSION = col * (glow * (1.0 - side) + flash * 0.5);
	ROUGHNESS = 1.0;
}
