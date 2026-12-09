shader_type canvas_item;

uniform int puck_count = 0;
uniform vec2 puck_positions[8];
uniform float puck_hidden[8];
uniform float inner_radius = 4.0;
uniform float outer_radius = 9.0;

void fragment() {
	if (COLOR.a > 0.0 && puck_count > 0) {
		vec2 tex_pos = UV / TEXTURE_PIXEL_SIZE;
		float outer_sq = outer_radius * outer_radius;
		float combined_mask = 1.0;
		for (int i = 0; i < puck_count; i++) {
			if (i >= 8) {
				break;
			}
			vec2 diff = tex_pos - puck_positions[i];
			float dist_sq = dot(diff, diff);
			if (dist_sq < outer_sq) {
				float dist = sqrt(dist_sq);
				float circle = smoothstep(inner_radius, outer_radius, dist);
				float mask = mix(1.0, circle, puck_hidden[i]);
				combined_mask = min(combined_mask, mask);
			}
		}
		COLOR.a *= combined_mask;
	}
}
