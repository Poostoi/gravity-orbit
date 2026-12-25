shader_type canvas_item;
render_mode blend_add;

uniform vec3 field_color : source_color = vec3(0.47, 0.86, 0.91);
uniform float inner_ratio = 0.25;
uniform float strength_tier = 0.5;
uniform float visibility = 0.78;

void fragment() {
	float d = length((UV - vec2(0.5)) * 2.0);
	if (d >= 1.0 || d < inner_ratio * 0.96) {
		COLOR = vec4(0.0);
	} else {
		float pull = 1.0 - smoothstep(inner_ratio, 1.0, d);
		float glow = pow(pull, mix(2.2, 1.5, strength_tier)) * mix(0.05, 0.14, strength_tier);
		COLOR = vec4(field_color, clamp(glow * visibility, 0.0, 0.22));
	}
}
