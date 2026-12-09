shader_type canvas_item;

varying vec4 custom_modulate;
void vertex() {
	custom_modulate = COLOR;
}

uniform vec4 helmet: source_color;
uniform vec4 shirt: source_color;
uniform vec4 pants: source_color;
uniform vec4 skin;
uniform vec4 nose;
uniform vec4 eye;
uniform vec4 replace_helmet: source_color;
uniform vec4 replace_shirt: source_color;
uniform vec4 replace_pants: source_color;
uniform vec4 replace_sleeve: source_color;
uniform vec4 replace_skin;
uniform vec4 replace_nose;
uniform vec4 replace_eye;
uniform sampler2D logo: filter_nearest, repeat_disable, hint_default_transparent;
uniform bool draw_logo = false;
uniform sampler2D number_tex: filter_nearest, repeat_disable, hint_default_transparent;
uniform bool draw_number = false;
uniform vec2 logo_pos = vec2(0.0, 0.0);
uniform float logo_offset_x = 0.0;
uniform float overlay_rotation = 0.0;
uniform bool overlay_flip_x = false;

const vec4 sleeves = vec4(float(0x7C) / 255.0, float(0xB0) / 255.0, float(0xF8) / 255.0, 1.0);
const vec4 neckline = vec4(float(0x49) / 255.0, float(0xB0) / 255.0, float(0xF8) / 255.0, 1.0);

const float precision_sq = 0.0025; // 0.05^2
const float logo_size = 32.0;
const float frame_width = 192.0;

void fragment() {
	vec4 orig = texture(TEXTURE, UV);
	if (orig.a <= 0.0) {
		float neighbors = max(
			max(
				texture(TEXTURE, UV + TEXTURE_PIXEL_SIZE * vec2(0.0, 1.0)).a,
				texture(TEXTURE, UV + TEXTURE_PIXEL_SIZE * vec2(0.0, -1.0)).a
			),
			max(
				texture(TEXTURE, UV + TEXTURE_PIXEL_SIZE * vec2(1.0, 0.0)).a,
				texture(TEXTURE, UV + TEXTURE_PIXEL_SIZE * vec2(-1.0, 0.0)).a
			)
		);
		COLOR = vec4(0.0, 0.0, 0.0, neighbors) * custom_modulate;
	} else {
		vec4 me = orig;
		bool is_shirt = false;
		vec4 d;
		d = orig - helmet;
		if (dot(d, d) <= precision_sq) {
			me = replace_helmet;
		} else {
			d = orig - shirt;
			if (dot(d, d) <= precision_sq) {
				me = (UV.y > 0.64) ? replace_pants : replace_shirt;
				is_shirt = true;
			} else {
				d = orig - pants;
				if (dot(d, d) <= precision_sq) {
					me = replace_shirt;
				} else {
					d = orig - skin;
					if (dot(d, d) <= precision_sq) {
						me = replace_skin;
					} else {
						d = orig - nose;
						if (dot(d, d) <= precision_sq) {
							me = replace_nose;
						} else {
							d = orig - eye;
							if (dot(d, d) <= precision_sq) {
								me = replace_eye;
							} else {
								d = orig - sleeves;
								if (dot(d, d) <= precision_sq) {
									me = replace_sleeve;
								} else {
									d = orig - neckline;
									if (dot(d, d) <= precision_sq) {
										me = replace_sleeve;
									}
								}
							}
						}
					}
				}
			}
		}

		if (is_shirt && (draw_logo || draw_number)) {
			vec2 tex_px = UV / TEXTURE_PIXEL_SIZE;
			vec2 frame_px = vec2(mod(tex_px.x, frame_width), tex_px.y);
			vec2 rel = frame_px - logo_pos;
			vec2 overlay_px = rel;
			if (overlay_rotation != 0.0 || overlay_flip_x) {
				float half_size = logo_size * 0.5;
				vec2 rot_d = rel - vec2(half_size);
				if (overlay_rotation != 0.0) {
					float c = cos(overlay_rotation);
					float s = sin(overlay_rotation);
					rot_d = vec2(c * rot_d.x + s * rot_d.y, -s * rot_d.x + c * rot_d.y);
				}
				if (overlay_flip_x) {
					rot_d.x = -rot_d.x;
				}
				overlay_px = rot_d + vec2(half_size);
			}
			float lx = overlay_px.x + logo_offset_x;
			float ly = overlay_px.y;
			if ((logo_offset_x == 0.0 || rel.x >= 0.0) && lx >= 0.0 && lx < logo_size && ly >= 0.0 && ly < logo_size) {
				vec2 overlay_uv = vec2(lx, ly) / logo_size;
				vec4 overlay_color = draw_logo ? texture(logo, overlay_uv) : texture(number_tex, overlay_uv);
				me.rgb = mix(me.rgb, overlay_color.rgb, overlay_color.a);
			}
		}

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
}
