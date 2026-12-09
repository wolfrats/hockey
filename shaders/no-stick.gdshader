shader_type canvas_item;

varying vec4 custom_modulate;
void vertex() {
	custom_modulate = COLOR;
}

const vec4 HELMET_COLOR = vec4(16.0 / 255.0, 100.0 / 255.0, 174.0 / 255.0, 1.0);
const vec4 SHIRT_COLOR = vec4(96.0 / 255.0, 176.0 / 255.0, 248.0 / 255.0, 1.0);
const vec4 SKATE_COLOR = vec4(96.0 / 255.0, 255.0 / 255.0, 248.0 / 255.0, 1.0);
const vec4 REF_DARK = vec4(0.01, 0.01, 0.01, 1.0);
const vec4 REF_STRIPE = vec4(211.0 / 255.0, 211.0 / 255.0, 211.0 / 255.0, 1.0);
const float PRECISION_SQ = 0.0025; // 0.05^2

void fragment() {
	vec4 orig = texture(TEXTURE, UV);
	float f = max(max(orig.r, orig.g), orig.b);
	if (orig.a <= 0.0 || f <= 0.0) {
		COLOR = vec4(0.0);
	} else {
		vec4 out_col = orig;
		vec4 d_shirt = orig - SHIRT_COLOR;
		vec4 d_helmet = orig - HELMET_COLOR;
		vec4 d_skate = orig - SKATE_COLOR;
		if (dot(d_shirt, d_shirt) <= PRECISION_SQ || dot(d_helmet, d_helmet) <= PRECISION_SQ || dot(d_skate, d_skate) <= PRECISION_SQ) {
			vec2 tex_px = floor(UV / TEXTURE_PIXEL_SIZE);
			if (mod(floor(tex_px.x / 6.0), 2.0) < 0.5 && tex_px.y > 95.0 && tex_px.y < 120.0) {
				out_col = REF_STRIPE;
			} else {
				out_col = REF_DARK;
			}
		}
		COLOR = out_col * custom_modulate;
	}
}
