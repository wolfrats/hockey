shader_type canvas_item;

varying vec4 custom_modulate;
void vertex() {
	custom_modulate = COLOR;
}

void fragment() {
	vec4 me = texture(TEXTURE, UV);
	float neighbors = 1.0;
	if (me.a < 1.0) {
		neighbors = max(me.a, max(
			max(
				texture(TEXTURE, UV + TEXTURE_PIXEL_SIZE * vec2(0.0, 1.0)).a,
				texture(TEXTURE, UV + TEXTURE_PIXEL_SIZE * vec2(0.0, -1.0)).a
			),
			max(
				texture(TEXTURE, UV + TEXTURE_PIXEL_SIZE * vec2(1.0, 0.0)).a,
				texture(TEXTURE, UV + TEXTURE_PIXEL_SIZE * vec2(-1.0, 0.0)).a
			)
		));
	}
	COLOR = (me * me.a + vec4(0.0, 0.0, 0.0, neighbors)) * custom_modulate;
}
