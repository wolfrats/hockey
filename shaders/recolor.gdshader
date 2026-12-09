shader_type canvas_item;

uniform vec4 original_0;
uniform vec4 original_1;
uniform vec4 original_2;
uniform vec4 original_3;
uniform vec4 original_4;
uniform vec4 original_5;
uniform vec4 original_6;

uniform vec4 replace_0;
uniform vec4 replace_1;
uniform vec4 replace_2;
uniform vec4 replace_3;
uniform vec4 replace_4;
uniform vec4 replace_5;
uniform vec4 replace_6;

const float precision_sq = 0.0001; // 0.01^2

vec4 swap_color(vec4 color) {
	if (color.a <= 0.0) {
		return color;
	}
	vec4 d;
	d = color - original_0; if (dot(d, d) <= precision_sq) return replace_0;
	d = color - original_1; if (dot(d, d) <= precision_sq) return replace_1;
	d = color - original_2; if (dot(d, d) <= precision_sq) return replace_2;
	d = color - original_3; if (dot(d, d) <= precision_sq) return replace_3;
	d = color - original_4; if (dot(d, d) <= precision_sq) return replace_4;
	d = color - original_5; if (dot(d, d) <= precision_sq) return replace_5;
	d = color - original_6; if (dot(d, d) <= precision_sq) return replace_6;
	return color;
}

void fragment() {
	COLOR = swap_color(texture(TEXTURE, UV));
}
