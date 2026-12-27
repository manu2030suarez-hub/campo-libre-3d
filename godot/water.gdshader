shader_type spatial;
render_mode cull_disabled, specular_schlick_ggx;
// Agua opaca (barata en celulares): profundidad, olas, espuma y reflejo del cielo.
uniform sampler2D ripples : hint_normal, repeat_enable, filter_linear_mipmap;
uniform sampler2D foam_noise : repeat_enable, filter_linear_mipmap;
uniform vec3 deep_color : source_color = vec3(0.07, 0.16, 0.17);
uniform vec3 shallow_color : source_color = vec3(0.22, 0.32, 0.25);
uniform vec3 sky_color : source_color = vec3(0.55, 0.65, 0.70);

varying vec3 world_pos;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 p = world_pos.xz;
	vec3 n1 = texture(ripples, p * 0.085 + TIME * vec2(0.018, 0.031)).xyz * 2.0 - 1.0;
	vec3 n2 = texture(ripples, p * 0.21 - TIME * vec2(0.033, 0.012)).xyz * 2.0 - 1.0;
	vec3 wave = normalize(vec3(n1.x + n2.x, 4.0, n1.y + n2.y));
	NORMAL = normalize((VIEW_MATRIX * vec4(wave, 0.0)).xyz);

	float edge = abs(UV.x - 0.5) * 2.0;
	vec3 color = mix(deep_color, shallow_color, smoothstep(0.25, 0.92, edge));
	float fresnel = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 4.0);
	color = mix(color, sky_color, fresnel * 0.45);
	color += (n1.x - n2.y) * 0.012;

	// Espuma irregular que va y viene en las orillas.
	float noise = texture(foam_noise, p * 0.16 + TIME * vec2(0.0, 0.025)).r;
	float surge = sin(TIME * 1.3 + p.y * 0.35) * 0.025;
	float foam = smoothstep(0.93, 1.03, edge + surge + (noise - 0.5) * 0.3) * 0.55;

	ALBEDO = mix(color, vec3(0.70, 0.73, 0.68), foam);
	ROUGHNESS = mix(0.12, 0.8, foam);
}