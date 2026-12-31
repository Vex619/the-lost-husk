shader_type canvas_item;
render_mode unshaded;

// Preserved legacy uniforms (exact names & defaults for all 30 rooms and verify_*.gd)
uniform vec4 fog_color : source_color = vec4(0.32, 0.42, 0.39, 1.0);
uniform float fog_alpha : hint_range(0.0, 1.0) = 0.42;
uniform float pixel_size : hint_range(0.5, 8.0) = 1.56;
uniform float step_fps : hint_range(0.0, 24.0) = 6.0;
uniform int bayer_mode : hint_range(2, 4) = 4;
uniform vec2 rect_size = vec2(1440.0, 800.0);
uniform vec4 light0 = vec4(0.25, 0.80, 0.35, 0.80);
uniform vec4 light1 = vec4(0.55, 0.80, 0.35, 0.80);
uniform vec4 light2 = vec4(0.80, 0.80, 0.30, 0.60);
uniform vec4 light3 = vec4(0.50, 0.80, 0.00, 0.00);

// Closed-form RDR2-inspired volumetric fog, analytical god-rays & dynamic Mie lighting
uniform vec4 scatter_color : source_color = vec4(0.22, 0.88, 0.82, 1.0);
uniform vec4 shaft_color : source_color = vec4(0.45, 0.68, 0.62, 0.24);
uniform vec4 shaft_xs = vec4(0.22, 0.52, 0.78, -1.0);
uniform vec4 shaft_geom = vec4(0.07, 0.15, 0.08, 0.28);
uniform vec4 fog_physics = vec4(1.45, 3.2, 0.72, -0.25);
uniform vec2 wind_vel = vec2(14.0, -2.5);
uniform vec4 player_light = vec4(0.5, 0.5, 0.26, 0.0);
uniform vec4 player_light_color : source_color = vec4(0.22, 0.96, 1.0, 1.0);
uniform vec4 flash_light = vec4(0.5, 0.25, 0.55, 0.0);
uniform vec4 flash_light_color : source_color = vec4(0.85, 0.94, 0.92, 1.0);
uniform float ign_blend : hint_range(0.0, 1.0) = 0.62;

// World-space reactive player wake & Cloak-Float air vortex (Pillar 2B)
global uniform vec4 husk_player_wake; // xy = player feet world pos, z = vx_norm, w = float_blend

const float INV_4PI = 0.0795774715;
const float TONAL_BANDS = 24.0;
const float ALPHA_CAP = 0.72;

const float BAYER2[4] = {
	0.125, 0.625,
	0.875, 0.375
};

const float BAYER4[16] = {
	0.03125, 0.53125, 0.15625, 0.65625,
	0.78125, 0.28125, 0.90625, 0.40625,
	0.21875, 0.71875, 0.09375, 0.59375,
	0.96875, 0.46875, 0.84375, 0.34375
};

float hash21(vec2 p) {
	p = fract(p * vec2(127.1, 311.7));
	p += dot(p, p + 34.12);
	return fract(p.x * p.y);
}

float value_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	float a = hash21(i);
	float b = hash21(i + vec2(1.0, 0.0));
	float c = hash21(i + vec2(0.0, 1.0));
	float d = hash21(i + vec2(1.0, 1.0));
	return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

float fbm2(vec2 p) {
	float v = 0.62 * value_noise(p);
	v += 0.38 * value_noise(p * 2.07 + vec2(13.7, 7.3));
	return v;
}

float bayer2(vec2 cell) {
	int x = int(mod(cell.x, 2.0)) & 1;
	int y = int(mod(cell.y, 2.0)) & 1;
	return BAYER2[x + y * 2];
}

float bayer4(vec2 cell) {
	int x = int(mod(cell.x, 4.0)) & 3;
	int y = int(mod(cell.y, 4.0)) & 3;
	return BAYER4[x + y * 4];
}

// Jorge Jimenez Interleaved Gradient Noise (math_equations_bible.md §4)
float ign(vec2 p) {
	return fract(52.9829189 * fract(0.06711056 * p.x + 0.00583715 * p.y));
}

// Henyey-Greenstein phase function (math_equations_bible.md §2.2)
float hg_phase(float mu, float g) {
	float g2 = g * g;
	float denom = max(1.0 + g2 - 2.0 * g * mu, 0.001);
	return ((1.0 - g2) * INV_4PI) / (denom * sqrt(denom));
}

float dual_hg(float mu, float g1, float g2) {
	return 0.75 * hg_phase(mu, g1) + 0.25 * hg_phase(mu, g2);
}

// 3-octave Oz Volumes multi-scattering (a=0.5, b=0.5, c=0.5; math_equations_bible.md §2.3)
float eval_oz_light(vec4 lgt, vec2 uv, float aspect, vec3 m_oct, float g1, float g2) {
	if (lgt.w <= 0.001 || lgt.z <= 0.001) {
		return 0.0;
	}
	vec2 d = uv - lgt.xy;
	d.x *= aspect;
	float dist = length(d);
	float r = max(lgt.z, 0.001);
	float u = dist / r;
	if (u >= 1.0) {
		return 0.0;
	}
	float atten = 1.0 - u * u;
	atten = atten * atten;
	float z_plane = r * 1.05;
	float mu = z_plane / sqrt(dist * dist + z_plane * z_plane);

	float oz = m_oct.x * dual_hg(mu, g1, g2);
	oz += m_oct.y * dual_hg(mu, 0.5 * g1, 0.5 * g2);
	oz += m_oct.z * dual_hg(mu, 0.25 * g1, 0.25 * g2);

	float raw_l = oz * 2.75 * atten * lgt.w;
	return raw_l / (1.0 + 0.62 * raw_l);
}

// Analytical diagonal volumetric god-ray shaft with crepuscular streaks,
// floor bounce scatter pool, and 1-cell floating dust motes.
vec3 eval_shaft(
	float sx,
	float idx,
	vec2 q_uv,
	vec2 cell,
	float q_time,
	float n_wisp,
	vec4 geom,
	vec2 w_vel
) {
	if (sx < 0.0) {
		return vec3(0.0);
	}
	float y = q_uv.y;
	float cx = sx + geom.z * y;
	float half_w = max(0.5 * mix(geom.x, geom.y, y), 0.002);
	float rel_x = (q_uv.x - cx) / half_w;
	float abs_x = abs(rel_x);
	if (abs_x >= 1.18) {
		return vec3(0.0);
	}

	float edge_t = clamp(1.0 - abs_x, 0.0, 1.0);
	float lateral = edge_t * sqrt(edge_t);
	float ceiling_fade = 0.78 + 0.22 * smoothstep(0.0, 0.05, y);
	float floor_fade = smoothstep(1.01, 0.85, y);
	float atten_y = exp(-0.92 * y) * ceiling_fade * floor_fade;
	float breath = 0.82 + 0.18 * sin(q_time * (0.65 + 0.14 * idx) + idx * 1.93);

	// Crisp crepuscular sub-rays carved by drifting ceiling grates & mist wisps
	float streak_coord = rel_x * 5.2 + idx * 7.3 + sin(q_time * 0.22 + idx) * 0.12;
	float streak_n = value_noise(vec2(streak_coord, y * 0.55 - q_time * 0.04));
	float sub_rays = 0.42 + 0.58 * smoothstep(0.18, 0.80, streak_n);
	float core_beam = pow(edge_t, 3.0) * 0.35;
	float beam = (lateral * sub_rays + core_beam) * atten_y * breath * (0.78 + 0.32 * n_wisp);

	// Subtle illuminated bounce pool where the shaft kisses the damp floor mist
	float floor_pool = smoothstep(0.68, 0.90, y) * smoothstep(1.0, 0.90, y)
		* smoothstep(1.18, 0.0, abs_x) * breath * 0.45;

	// Sparse twinkling 1-cell dust motes drifting inside the shaft
	float dust = 0.0;
	if (geom.w > 0.001 && lateral > 0.10) {
		vec2 mote_drift = floor(vec2(w_vel.x * 0.08, w_vel.y * 0.08 + 1.8) * q_time);
		float m_hash = hash21(cell - mote_drift + vec2(idx * 37.1, 19.7));
		if (m_hash > 0.9922) {
			float twinkle = 0.5 + 0.5 * sin(q_time * 3.4 + m_hash * 628.3);
			dust = step(0.40, twinkle) * (0.55 + 0.45 * twinkle) * lateral * atten_y * geom.w;
		}
	}

	return vec3(beam, dust, floor_pool);
}

void fragment() {
	// 1. Pixel-grid quantization & rollover-safe stepped time
	vec2 safe_rect = max(rect_size, vec2(16.0));
	float px = max(pixel_size, 1.0);
	vec2 cell = floor(UV * safe_rect / px);
	vec2 world_px = (cell + 0.5) * px;
	vec2 q_uv = clamp(world_px / safe_rect, vec2(0.0), vec2(1.0));
	float aspect = safe_rect.x / safe_rect.y;

	float t_mod = mod(TIME, 3600.0);
	float q_time = step_fps > 0.0 ? floor(t_mod * step_fps) / step_fps : t_mod;

	// 2. Real-time Player Wake & Cloak-Float Vortex Distortion in Fog (Pillar 2B)
	vec2 wake_warp = vec2(0.0);
	float wake_parting = 0.0;
	if (husk_player_wake.x > -5000.0) {
		vec2 p_center = husk_player_wake.xy + vec2(0.0, -30.0);
		vec2 rel = world_px - p_center;
		float float_str = clamp(husk_player_wake.w, 0.0, 1.0);
		float wake_r = mix(115.0, 165.0, float_str);
		float d = length(rel);
		if (d < wake_r && d > 1.0) {
			float prox = 1.0 - smoothstep(10.0, wake_r, d);
			vec2 dir = rel / d;
			float swirl_s = (0.45 * abs(husk_player_wake.z) + 0.85 * float_str);
			// Dipole trailing eddy behind horizontal motion + outward cloak draft ring while floating
			vec2 tangent = vec2(-dir.y, dir.x) * (sign(rel.y + 0.1) * husk_player_wake.z);
			wake_warp = (dir * (18.0 + 26.0 * float_str) + tangent * 22.0) * prox * prox * swirl_s;
			wake_parting = prox * prox * clamp(0.18 + 0.24 * abs(husk_player_wake.z) + 0.34 * float_str, 0.0, 0.56);
		}
	}

	// 3. Domain-warped 2-layer billowy FBM turbulence (Intel UHD fast-path: 12 hashes/px)
	vec2 adv_px = world_px - wake_warp;
	vec2 drift1 = wind_vel * q_time;
	vec2 drift2 = vec2(wind_vel.x * 0.55 - wind_vel.y * 0.25, wind_vel.y * 0.70 - 3.0) * q_time;
	vec2 base_p = (adv_px - drift1) * 0.0021;
	float w_n = value_noise(base_p * 1.15 + vec2(3.1, 1.7));
	vec2 warp = (vec2(w_n, fract(w_n * 3.7 + base_p.x * 0.35 - base_p.y * 0.28)) - 0.5) * 1.35;

	float n_macro = fbm2(base_p + warp);
	float n_wisp = value_noise((adv_px - drift2) * 0.0052 + warp * 0.75 + vec2(5.2, 11.8));
	float macro_b = smoothstep(0.22, 0.80, n_macro);
	float wisp_ridge = clamp(1.0 - abs(2.0 * n_wisp - 1.0), 0.0, 1.0);
	wisp_ridge = wisp_ridge * wisp_ridge;
	float pocket_mask = smoothstep(0.14, 0.72, macro_b * 0.66 + wisp_ridge * 0.54);
	float turb = clamp(mix(0.20, 1.45, pocket_mask), 0.14, 1.45);

	// 4. Closed-form Exponential Height Optical Depth integral (math_equations_bible.md §2.1)
	float rho0 = max(fog_physics.x, 0.0);
	float beta = max(fog_physics.y, 0.001);
	float g1 = clamp(fog_physics.z, -0.95, 0.95);
	float g2 = clamp(fog_physics.w, -0.95, 0.95);

	float h_above_floor = clamp(1.0 - q_uv.y, 0.0, 1.0);
	float h_warped = max(h_above_floor + (n_macro - 0.5) * 0.22 + (n_wisp - 0.5) * 0.09, 0.0);
	float D = 0.84 + 0.36 * n_macro;
	float dy = (0.52 - q_uv.y) * 0.32;
	float beta_dy_D = clamp(beta * dy * D, -8.0, 8.0);
	float depth_integral = abs(beta_dy_D) < 1e-4
		? D * (1.0 - 0.5 * beta_dy_D)
		: D * ((1.0 - exp(-beta_dy_D)) / beta_dy_D);

	// Ground carpet + faint vaulted upper-room atmospheric perspective band
	float tau_ground = rho0 * exp(-beta * h_warped) * depth_integral * turb;
	float tau_vault = rho0 * 0.14 * smoothstep(0.65, 0.15, q_uv.y) * (0.45 + 0.55 * n_wisp);
	float tau = clamp(tau_ground + tau_vault, 0.0, 12.0);
	float T = exp(-tau);
	float fog_in = (1.0 - T) * (1.0 - wake_parting);

	// 5. Analytical Diagonal Volumetric God-Rays (up to 4 shafts)
	float shaft_total = 0.0;
	float dust_total = 0.0;
	float pool_total = 0.0;
	if (shaft_color.a > 0.001) {
		vec3 s0 = eval_shaft(shaft_xs.x, 0.0, q_uv, cell, q_time, n_wisp, shaft_geom, wind_vel);
		vec3 s1 = eval_shaft(shaft_xs.y, 1.0, q_uv, cell, q_time, n_wisp, shaft_geom, wind_vel);
		vec3 s2 = eval_shaft(shaft_xs.z, 2.0, q_uv, cell, q_time, n_wisp, shaft_geom, wind_vel);
		vec3 s3 = eval_shaft(shaft_xs.w, 3.0, q_uv, cell, q_time, n_wisp, shaft_geom, wind_vel);
		shaft_total = clamp(s0.x + s1.x + s2.x + s3.x, 0.0, 1.35);
		dust_total = clamp(s0.y + s1.y + s2.y + s3.y, 0.0, 1.0);
		pool_total = clamp(s0.z + s1.z + s2.z + s3.z, 0.0, 0.85);
	}

	// 6. Dual-Lobe HG + 3-Octave Oz Volumes Multi-Scattering (§2.2 & §2.3)
	float tau_aerosol = 0.18 * rho0 * (0.45 + 0.55 * turb) + shaft_total * 0.82;
	float tau_scatter = clamp(tau + tau_aerosol, 0.0, 12.0);
	vec3 m_oct = vec3(
		1.0 - exp(-tau_scatter),
		0.5 * (1.0 - exp(-0.5 * tau_scatter)),
		0.25 * (1.0 - exp(-0.25 * tau_scatter))
	);

	float static_scatter = 0.0;
	static_scatter += eval_oz_light(light0, q_uv, aspect, m_oct, g1, g2);
	static_scatter += eval_oz_light(light1, q_uv, aspect, m_oct, g1, g2);
	static_scatter += eval_oz_light(light2, q_uv, aspect, m_oct, g1, g2);
	static_scatter += eval_oz_light(light3, q_uv, aspect, m_oct, g1, g2);
	static_scatter = clamp(static_scatter, 0.0, 1.35);

	float player_scatter = eval_oz_light(player_light, q_uv, aspect, m_oct, g1, g2);
	float flash_scatter = eval_oz_light(flash_light, q_uv, aspect, m_oct, g1, g2);

	// Crisp twinkling dust motes caught right inside the wanderer's lantern Mie halo
	if (player_scatter > 0.14) {
		vec2 p_drift = floor(vec2(wind_vel.x * 0.05, -2.4) * q_time);
		float pm = hash21(cell - p_drift + vec2(91.3, 47.1));
		if (pm > 0.9938) {
			float tw = 0.5 + 0.5 * sin(q_time * 4.2 + pm * 512.0);
			dust_total = max(dust_total, step(0.45, tw) * player_scatter * 0.55);
		}
	}

	// Subtle fog cavity lift around player lantern so player silhouette stays razor-sharp in dense mist
	float cavity_lift = 0.0;
	if (player_light.w > 0.001 && player_light.z > 0.001) {
		vec2 pd = q_uv - player_light.xy;
		pd.x *= aspect;
		float p_u = length(pd) / max(player_light.z, 0.001);
		cavity_lift = smoothstep(0.55, 0.06, p_u) * clamp(player_light.w, 0.0, 1.0);
	}
	float body_fog = fog_in * (1.0 - 0.34 * cavity_lift);

	// 7. Silky IGN-Dominant Anti-Banding Dithering (eliminates 2x2 screen-door checkerboard completely)
	float bayer = bayer4(cell);
	float eff_ign = max(ign_blend, 0.84);
	float dither = clamp(mix(bayer, ign(FRAGCOORD.xy), clamp(eff_ign, 0.0, 1.0)), 0.0, 0.999);

	float mist_alpha = (
		body_fog * (0.48 + clamp(static_scatter * 0.50 + player_scatter * 0.62 + pool_total * 0.35, 0.0, 0.86))
		+ player_scatter * 0.30
	) * (1.0 - 0.28 * cavity_lift) * fog_alpha;
	float shaft_alpha = (shaft_total + pool_total * 0.48) * shaft_color.a * (1.0 + flash_scatter * 0.72);
	float dust_alpha = dust_total * clamp(shaft_color.a * 2.5 + 0.16, 0.0, 0.72) * (1.0 + flash_scatter * 0.50);
	float flash_alpha = flash_scatter * (0.28 + 0.45 * fog_alpha);

	float combined_alpha = 1.0
		- (1.0 - clamp(mist_alpha, 0.0, ALPHA_CAP))
		* (1.0 - clamp(shaft_alpha, 0.0, 0.62))
		* (1.0 - clamp(flash_alpha, 0.0, 0.62));
	combined_alpha = clamp(combined_alpha + dust_alpha, 0.0, ALPHA_CAP);

	float alpha_norm = clamp(combined_alpha / ALPHA_CAP, 0.0, 1.0);
	float q_alpha = (floor(alpha_norm * TONAL_BANDS + dither) / TONAL_BANDS) * ALPHA_CAP;
	float out_alpha = clamp(max(q_alpha, dust_alpha * 0.94), 0.0, ALPHA_CAP);

	// Smooth, banding-free layered Visual Bible 02 oxblood-slate -> cold corpse-verdigris -> Mie & shaft glow
	vec3 shadow_mist = fog_color.rgb * vec3(0.50, 0.42, 0.48) + vec3(0.020, 0.009, 0.015);
	float body_t = clamp(body_fog * 0.82 + static_scatter * 0.42 + pool_total * 0.28, 0.0, 1.0);
	vec3 col = mix(shadow_mist, fog_color.rgb, body_t);

	col = mix(col, scatter_color.rgb, clamp(static_scatter * 0.74, 0.0, 0.74));

	float shaft_w = clamp(shaft_alpha / max(mist_alpha + shaft_alpha, 0.001), 0.0, 1.0);
	col = mix(col, shaft_color.rgb, shaft_w);

	col = mix(col, player_light_color.rgb, clamp(player_scatter * 0.76, 0.0, 0.78));
	col = mix(col, flash_light_color.rgb, clamp(flash_scatter * 0.92, 0.0, 0.88));
	col += vec3((dither - 0.5) * (2.0 / 255.0));

	if (dust_total > 0.01) {
		vec3 mote_col = mix(shaft_color.rgb, vec3(0.92, 0.96, 0.92), 0.52);
		col = mix(col, mote_col, clamp(dust_total * 1.45, 0.0, 0.92));
	}

	COLOR = vec4(col, out_alpha);
}
