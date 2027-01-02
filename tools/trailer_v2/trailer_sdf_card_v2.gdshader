shader_type canvas_item;
// Pure-math 4K60 SDF background & atmosphere shader for The Lost Husk Trailer v2 cards.
// Visual Bible Ossuary Palette: #040305 abyss, #D8E4DE bone white, #38F5FF parry cyan, #A63434 oxblood rust, #32423B verdigris.
// Modes:
//   1 = LIGHT IS SAFETY.            (breathing safe-lantern halo over obsidian abyss)
//   2 = CONSUME THE FALLEN. / WEAR  (organic ossuary rings + crisp hard-swap pulse at progress=0.50)
//   3 = WHEN THE LIGHT DIES / WAKES (collapsing dying ring -> monochrome fracture hairline at progress=0.50)
//   4 = THE LOST HUSK               (eclipse motif + Gothic ossuary rib-gate + twin steel slashes + calm ember field)

uniform int card_mode = 1;
uniform float progress = 0.0;
uniform int quality_steps = 44;
uniform float pixel_size = 3.0;
uniform float fog_density = 0.05;
uniform float fog_falloff = 0.22;
uniform float scatter_g = 0.74;
uniform float flash_amount = 0.0;
uniform float seed_val = 777.0;
uniform float filament_strength = 1.0;
uniform float center_dim = 0.66;

const float PI_VAL = 3.14159265359;
const float MAX_DIST = 26.0;
const float HIT_EPS = 0.0025;

const vec3 COL_ABYSS = vec3(0.016, 0.012, 0.020);     // #040305
const vec3 COL_PLUM = vec3(0.086, 0.043, 0.055);      // #160B0E
const vec3 COL_OXBLOOD = vec3(0.251, 0.086, 0.094);   // #401618
const vec3 COL_RUST = vec3(0.651, 0.204, 0.204);      // #A63434
const vec3 COL_VERDIGRIS = vec3(0.196, 0.259, 0.231); // #32423B
const vec3 COL_BONE = vec3(0.490, 0.522, 0.482);      // #7D857B
const vec3 COL_FOG = vec3(0.553, 0.620, 0.569);       // #8D9E91
const vec3 COL_PALE = vec3(0.847, 0.894, 0.871);      // #D8E4DE
const vec3 COL_CYAN = vec3(0.220, 0.961, 1.000);      // #38F5FF

float hash11(float p) {
	p = fract(p * 0.1031);
	p *= p + 33.33;
	p *= p + p;
	return fract(p);
}

float hash21(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

float hash31(vec3 p3) {
	p3 = fract(p3 * 0.1031);
	p3 += dot(p3, p3.zyx + 31.32);
	return fract((p3.x + p3.y) * p3.z);
}

float value_noise3(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	vec3 u = f * f * (3.0 - 2.0 * f);
	float n000 = hash31(i + vec3(0.0, 0.0, 0.0));
	float n100 = hash31(i + vec3(1.0, 0.0, 0.0));
	float n010 = hash31(i + vec3(0.0, 1.0, 0.0));
	float n110 = hash31(i + vec3(1.0, 1.0, 0.0));
	float n001 = hash31(i + vec3(0.0, 0.0, 1.0));
	float n101 = hash31(i + vec3(1.0, 0.0, 1.0));
	float n011 = hash31(i + vec3(0.0, 1.0, 1.0));
	float n111 = hash31(i + vec3(1.0, 1.0, 1.0));
	float nx00 = mix(n000, n100, u.x);
	float nx10 = mix(n010, n110, u.x);
	float nx01 = mix(n001, n101, u.x);
	float nx11 = mix(n011, n111, u.x);
	return mix(mix(nx00, nx10, u.y), mix(nx01, nx11, u.y), u.z);
}

float fbm3(vec3 p) {
	float sum = 0.0;
	float amp = 0.5;
	float freq = 1.0;
	for (int i = 0; i < 4; i++) {
		sum += amp * value_noise3(p * freq);
		freq *= 2.03;
		amp *= 0.5;
	}
	return sum;
}

float ridged_fbm3(vec3 p) {
	float sum = 0.0;
	float amp = 0.5;
	float freq = 1.0;
	for (int i = 0; i < 3; i++) {
		float n = 1.0 - abs(value_noise3(p * freq) * 2.0 - 1.0);
		sum += amp * n * n;
		freq *= 2.11;
		amp *= 0.5;
	}
	return sum;
}

float ign(vec2 px) {
	return fract(52.9829189 * fract(dot(px, vec2(0.06711056, 0.00583715))));
}

float bayer4x4(ivec2 p) {
	int idx = (p.x & 3) + (p.y & 3) * 4;
	if (idx == 0) return 0.0 / 16.0;
	if (idx == 1) return 8.0 / 16.0;
	if (idx == 2) return 2.0 / 16.0;
	if (idx == 3) return 10.0 / 16.0;
	if (idx == 4) return 12.0 / 16.0;
	if (idx == 5) return 4.0 / 16.0;
	if (idx == 6) return 14.0 / 16.0;
	if (idx == 7) return 6.0 / 16.0;
	if (idx == 8) return 3.0 / 16.0;
	if (idx == 9) return 11.0 / 16.0;
	if (idx == 10) return 1.0 / 16.0;
	if (idx == 11) return 9.0 / 16.0;
	if (idx == 12) return 15.0 / 16.0;
	if (idx == 13) return 7.0 / 16.0;
	if (idx == 14) return 13.0 / 16.0;
	return 5.0 / 16.0;
}

float heightFogTransmittance(vec3 ro, vec3 rd, float dist, float sigma0, float k, float y0) {
	float h0 = ro.y - y0;
	float h1 = h0 + rd.y * dist;
	float hMin = min(h0, h1);
	float hMax = max(h0, h1);
	float kDelta = k * (hMax - hMin);
	float f = (abs(kDelta) < 1e-4) ? (1.0 - 0.5 * kDelta) : ((1.0 - exp(-kDelta)) / kDelta);
	float optDepth = sigma0 * dist * exp(-clamp(k * hMin, -30.0, 30.0)) * f;
	return exp(-max(optDepth, 0.0));
}

float phaseHG(float cosTheta, float g) {
	float g2 = g * g;
	float denom = max(1.0 + g2 - 2.0 * g * cosTheta, 0.001);
	return (1.0 - g2) / (4.0 * PI_VAL * pow(denom, 1.5));
}

float d_ggx(float NoH, float roughness) {
	float a = max(roughness * roughness, 0.002);
	float a2 = a * a;
	float d = NoH * NoH * (a2 - 1.0) + 1.0;
	return a2 / max(PI_VAL * d * d, 1e-5);
}

vec3 f_schlick(float cosTheta, vec3 F0) {
	return F0 + (1.0 - F0) * pow(clamp(1.0 - cosTheta, 0.0, 1.0), 5.0);
}

float g_schlick_ggx(float NoV, float roughness) {
	float r = roughness + 1.0;
	float k = (r * r) * 0.125;
	return NoV / max(NoV * (1.0 - k) + k, 1e-5);
}

vec3 pbrDirect(vec3 N, vec3 V, vec3 L, vec3 radiance, vec3 albedo, float metallic, float roughness) {
	vec3 H = normalize(V + L);
	float NoL = max(dot(N, L), 0.0);
	float NoV = max(dot(N, V), 1e-4);
	float NoH = max(dot(N, H), 0.0);
	float HoV = max(dot(H, V), 0.0);
	vec3 F0 = mix(vec3(0.04), albedo, metallic);
	float D = d_ggx(NoH, roughness);
	float G = g_schlick_ggx(NoV, roughness) * g_schlick_ggx(NoL, roughness);
	vec3 F = f_schlick(HoV, F0);
	vec3 spec = (D * G * F) / max(4.0 * NoV * NoL, 1e-4);
	vec3 kD = (1.0 - F) * (1.0 - metallic);
	return (kD * albedo / PI_VAL + spec) * radiance * NoL;
}

vec2 silkFilament(vec2 p, float x_from, float x_to, float y_offset, float slope, float bow, float crack_amp, float crack_seed, float sharpness) {
	float head = clamp(x_to, -2.5, 2.5);
	float tail = clamp(x_from, -2.5, 2.5);
	float span_min = min(head, tail);
	float span_max = max(head, tail);
	float norm_x = clamp((p.x + 1.8) / 3.6, 0.0, 1.0);
	float crack = (value_noise3(vec3(p.x * 5.2, crack_seed, crack_seed * 0.37)) - 0.5) * crack_amp;
	float crack_fine = (value_noise3(vec3(p.x * 16.5, crack_seed + 9.4, 2.1)) - 0.5) * (crack_amp * 0.34);
	float y_curve = y_offset + p.x * slope + sin(norm_x * PI_VAL) * bow + crack + crack_fine;
	float dy = abs(p.y - y_curve);
	float dx_out = max(max(span_min - p.x, p.x - span_max), 0.0);
	float seg_dist = length(vec2(dx_out * 1.15, dy));
	float edge_taper = smoothstep(0.0, 0.28, norm_x) * smoothstep(1.0, 0.72, norm_x);
	float tip_dist = length(vec2(p.x - head, p.y - (y_offset + head * slope + sin(clamp((head + 1.8) / 3.6, 0.0, 1.0) * PI_VAL) * bow)));
	float core = exp(-seg_dist * (195.0 * sharpness)) * (0.48 + 0.52 * edge_taper);
	float tight = exp(-seg_dist * (32.0 * sharpness)) * 0.30 * (0.35 + 0.65 * edge_taper);
	float spark = exp(-tip_dist * 34.0) * 0.72 + exp(-tip_dist * 10.0) * 0.14;
	float spill = exp(-seg_dist * 6.5) * 0.12;
	return vec2(core + tight + spark * 0.42, spill + exp(-tip_dist * 4.5) * 0.06);
}

float sporeMotes(vec2 ndc, vec2 drift, float grid_scale, float mote_thresh, float t_seed) {
	vec2 gp = (ndc + drift) * grid_scale;
	vec2 cell = floor(gp);
	vec2 f = fract(gp) - 0.5;
	float r = hash21(cell + vec2(t_seed * 0.13, t_seed * 0.29));
	if (r < mote_thresh) {
		return 0.0;
	}
	vec2 jitter = vec2(hash21(cell + 17.3), hash21(cell + 43.7)) - 0.5;
	float d = length(f - jitter * 0.60);
	float twinkle = 0.55 + 0.45 * sin(t_seed * 3.1 + r * 52.0);
	float size = mix(0.08, 0.19, (r - mote_thresh) / max(1.0 - mote_thresh, 0.01));
	float core = smoothstep(size, size * 0.20, d);
	float halo = exp(-d * 7.2) * 0.30 * smoothstep(0.45, 0.12, d);
	return (core + halo) * twinkle;
}

mat2 rot2(float a) {
	float c = cos(a);
	float s = sin(a);
	return mat2(vec2(c, -s), vec2(s, c));
}

float sdBox(vec3 p, vec3 b) {
	vec3 q = abs(p) - b;
	return length(max(q, 0.0)) + min(max(q.x, max(q.y, q.z)), 0.0);
}

float sdCylinder(vec3 p, float h, float r) {
	vec2 d = abs(vec2(length(p.xz), p.y)) - vec2(r, h);
	return min(max(d.x, d.y), 0.0) + length(max(d, 0.0));
}

float sdTorus(vec3 p, vec2 t) {
	vec2 q = vec2(length(p.xz) - t.x, p.y);
	return length(q) - t.y;
}

float smin(float a, float b, float k) {
	float h = max(k - abs(a - b), 0.0) / max(k, 1e-4);
	return min(a, b) - h * h * k * 0.25;
}

float sdPointedArch2D(vec2 p, float span, float c_offset, float y_base, float half_thick) {
	float R = span + c_offset;
	float dy = max(p.y - y_base, 0.0);
	return abs(length(vec2(abs(p.x) + c_offset, dy)) - R) - half_thick;
}

vec2 mapScene(vec3 p) {
	float t = progress;
	float res_d = 100.0;
	float res_m = 0.0;

	if (card_mode == 1) {
		// Subtle distant lantern sanctuary arch framing open abyssal center
		vec3 rp = p - vec3(0.0, -0.25, -8.5);
		rp.z = mod(rp.z + 2.4, 4.8) - 2.4;
		float arch = sdPointedArch2D(rp.xy, 4.1, 2.5, -0.6, 0.16);
		float ring = max(arch, abs(rp.z) - 0.18);
		res_d = ring;
		res_m = 3.0;
		float floor_d = p.y + 4.0;
		if (floor_d < res_d) { res_d = floor_d; res_m = 1.0; }
	} else if (card_mode == 2) {
		// Interlocking thin ossuary rings rotating quietly behind stark copy
		vec3 q = p - vec3(0.0, 0.0, -7.2);
		vec3 r1 = q;
		r1.yz = rot2(1.5708 + t * 0.45) * r1.yz;
		float s1 = sdTorus(r1, vec2(2.85, 0.09));
		vec3 r2 = q;
		r2.xy = rot2(0.8 - t * 0.65) * r2.xy;
		r2.yz = rot2(1.22) * r2.yz;
		float s2 = sdTorus(r2, vec2(2.25, 0.08));
		res_d = min(s1, s2);
		res_m = 1.0;
		float wall = 6.2 - length(p.xy);
		if (wall < res_d) { res_d = wall; res_m = 0.0; }
	} else if (card_mode == 4) {
		// Monumental Gothic ossuary rib-gate framing the open center eclipse + title
		vec3 q = p - vec3(0.0, -0.35, -8.0);
		float pier_l = sdBox(q - vec3(-4.85, -0.35, 0.0), vec3(0.62, 4.2, 0.80));
		float pier_r = sdBox(q - vec3(4.85, -0.35, 0.0), vec3(0.62, 4.2, 0.80));
		float base_l = sdBox(q - vec3(-4.85, -3.55, 0.25), vec3(0.98, 0.50, 1.10));
		float base_r = sdBox(q - vec3(4.85, -3.55, 0.25), vec3(0.98, 0.50, 1.10));
		float gate = smin(min(pier_l, pier_r), min(base_l, base_r), 0.28);
		gate += (ridged_fbm3(q * 0.72 + vec3(seed_val * 0.017)) - 0.5) * 0.10;
		res_d = gate;
		res_m = 0.0;

		vec3 rp = q;
		rp.z = mod(rp.z + 1.9, 3.8) - 1.9;
		float arch_2d = sdPointedArch2D(rp.xy, 4.65, 2.85, -0.25, 0.22);
		float rib_slab = max(arch_2d, abs(rp.z) - 0.24);
		float rib_back_clip = max(rib_slab, q.z - 2.4);
		if (rib_back_clip < res_d) { res_d = rib_back_clip; res_m = 3.0; }

		float floor_d = p.y + 4.10;
		if (floor_d < res_d) { res_d = floor_d; res_m = 1.0; }
	} else {
		// Mode 3: Pure minimal void with distant faint containment curve
		float floor_d = p.y + 4.4;
		res_d = floor_d;
		res_m = 1.0;
	}
	return vec2(res_d, res_m);
}

vec3 calcNormal(vec3 p) {
	const vec2 e = vec2(0.015, 0.0);
	float d = mapScene(p).x;
	return normalize(vec3(
		mapScene(p + e.xyy).x - d,
		mapScene(p + e.yxy).x - d,
		mapScene(p + e.yyx).x - d
	));
}

float calcAO(vec3 p, vec3 n) {
	float occ = 0.0;
	float sca = 1.0;
	for (int i = 1; i <= 4; i++) {
		float h = 0.14 * float(i);
		occ += (h - mapScene(p + n * h).x) * sca;
		sca *= 0.65;
	}
	return clamp(1.0 - 1.9 * occ, 0.0, 1.0);
}

void fragment() {
	float p_sz = max(pixel_size, 1.0);
	vec2 res = vec2(1.0) / max(SCREEN_PIXEL_SIZE, vec2(1e-5));
	vec2 q_px = floor(UV * res / p_sz);
	vec2 q_uv = (q_px * p_sz + 0.5 * p_sz) / res;
	vec2 ndc = q_uv * 2.0 - 1.0;
	ndc.y = -ndc.y;
	float aspect = res.x / max(res.y, 1.0);
	ndc.x *= aspect;

	float t = clamp(progress, 0.0, 1.0);
	float drift_z = (card_mode == 4) ? (-t * 0.45) : (-t * 0.30);
	float sway_x = sin(t * PI_VAL + float(card_mode) * 1.1) * 0.08;
	vec3 ro = vec3(sway_x, 0.06, 1.65 + drift_z);
	vec3 rd = normalize(vec3(ndc.x * 0.88, ndc.y * 0.88, -1.45));

	int steps = clamp(quality_steps, 16, 64);
	float t_dist = 0.15 + ign(q_px) * 0.10;
	float hit_mat = -1.0;
	vec3 hit_pos = ro;
	for (int i = 0; i < 64; i++) {
		if (i >= steps) break;
		vec3 pos = ro + rd * t_dist;
		vec2 m = mapScene(pos);
		if (m.x < HIT_EPS) {
			hit_mat = m.y;
			hit_pos = pos;
			break;
		}
		t_dist += max(m.x * 0.90, 0.04);
		if (t_dist > MAX_DIST) break;
	}

	vec3 col = COL_ABYSS;
	float slash_flare = 0.0;
	float rift_open = 0.0;
	if (card_mode == 4) {
		float flare_d = (t - 0.048) / 0.032;
		slash_flare = max(exp(-(flare_d * flare_d)) * 0.95, clamp(flash_amount, 0.0, 1.0));
		rift_open = smoothstep(0.02, 0.22, t);
	}

	if (hit_mat >= 0.0) {
		vec3 N = calcNormal(hit_pos);
		vec3 V = -rd;
		float ao = calcAO(hit_pos, N);
		vec3 albedo = (hit_mat > 2.5) ? (COL_BONE * 0.45) : (hit_mat > 0.5 ? mix(COL_VERDIGRIS, COL_PLUM, 0.5) : COL_OXBLOOD * 0.55);
		float metallic = (hit_mat > 0.5 && hit_mat < 1.5) ? 0.65 : 0.08;
		float roughness = (hit_mat > 0.5 && hit_mat < 1.5) ? 0.45 : 0.78;

		if (card_mode == 1) {
			float breath = 0.86 + 0.14 * sin(t * 4.2);
			vec3 l_col = mix(COL_VERDIGRIS, COL_CYAN, 0.35) * (0.42 * breath);
			col = pbrDirect(N, V, normalize(vec3(0.0, 0.2, 0.98)), l_col, albedo * 0.52, metallic, roughness) * ao;
		} else if (card_mode == 2) {
			float swap_kick = exp(-pow((t - 0.50) / 0.06, 2.0));
			vec3 l_col = mix(COL_VERDIGRIS, COL_RUST, 0.35 + swap_kick * 0.45) * (0.58 + swap_kick * 0.90);
			col = pbrDirect(N, V, normalize(vec3(0.32, 0.55, 0.78)), l_col, albedo * 0.62, metallic, roughness) * ao;
		} else if (card_mode == 4) {
			float pulse = 0.88 + 0.12 * sin(t * 7.5);
			float flank_lift = 0.70 + 0.65 * smoothstep(2.0, 5.2, abs(hit_pos.x)) + 0.32 * smoothstep(0.9, 3.2, hit_pos.y);
			vec3 cyan_rad = COL_CYAN * (0.72 * rift_open * pulse + slash_flare * 1.45) * flank_lift;
			vec3 rust_rad = COL_RUST * (0.74 * rift_open * pulse + slash_flare * 1.40) * flank_lift;
			vec3 lit = pbrDirect(N, V, normalize(vec3(-0.62, 0.35, 0.70)), cyan_rad, albedo, metallic, roughness);
			lit += pbrDirect(N, V, normalize(vec3(0.62, -0.18, 0.76)), rust_rad, albedo, metallic, roughness);
			lit += pbrDirect(N, V, normalize(vec3(0.0, -0.78, 0.62)), mix(COL_VERDIGRIS, COL_BONE, 0.38) * (0.45 * rift_open + 0.50 * slash_flare), albedo, metallic, roughness);
			float depth_dim = exp(-max(t_dist - 8.0, 0.0) * 0.13);
			col = (lit * ao) * depth_dim;
		} else {
			col = COL_ABYSS;
		}
	}

	float trans = heightFogTransmittance(ro, rd, min(t_dist, MAX_DIST), fog_density, fog_falloff, -2.5);
	float hg = phaseHG(dot(rd, normalize(vec3(0.0, 0.25, -1.0))), scatter_g);

	// Mode-specific atmosphere & razor-clean iconic motifs
	if (card_mode == 1) {
		// LIGHT IS SAFETY.: Breathing soft safe-lantern circle over obsidian abyss (hard-cut out!)
		float r = length(ndc * vec2(0.96, 1.0));
		float breath = 0.88 + 0.12 * sin(t * 4.5);
		float in_env = smoothstep(0.0, 0.08, t);
		float ring_r = 0.62 + 0.015 * sin(t * 4.5);
		float halo_ring = exp(-pow(abs(r - ring_r) * 34.0, 1.6)) * 0.22;
		float warm_pool = exp(-r * r * 1.45) * 0.13;
		float haze = fbm3(vec3(ndc * 1.25 - vec2(t * 0.12, 0.0), t * 0.25 + seed_val * 0.002));
		vec3 safe_tint = mix(COL_VERDIGRIS, COL_CYAN, 0.42);
		col = mix(COL_ABYSS + safe_tint * (warm_pool * (0.7 + 0.3 * haze) + halo_ring) * breath, col, clamp(trans * 0.35, 0.0, 1.0));
		col += COL_PALE * halo_ring * 0.32 * breath;
		float mote = sporeMotes(ndc, vec2(-t * 0.05, -t * 0.10), 14.0, 0.86, seed_val + 4.0);
		col += mix(COL_FOG, COL_CYAN, 0.35) * mote * 0.22 * exp(-r * r * 1.1);
		col *= in_env;
	} else if (card_mode == 2) {
		// CONSUME THE FALLEN. / WEAR THEIR SHAPE. — subtle verdigris/rust abyss pulse (hard-cut out!)
		float swap_flash = exp(-pow((t - 0.50) / 0.025, 2.0));
		float haze = fbm3(vec3(ndc * 1.4 + vec2(t * 0.2, -t * 0.1), t * 0.4 + seed_val * 0.003));
		vec3 fog_c = mix(COL_ABYSS, mix(COL_PLUM, COL_VERDIGRIS, 0.45), haze * 0.28);
		col = mix(fog_c, col, clamp(trans * 0.65, 0.0, 1.0));
		float r = length(ndc);
		float ring = exp(-pow(abs(r - 0.72) * 28.0, 1.5)) * (0.09 + 0.28 * swap_flash);
		col += mix(COL_VERDIGRIS, COL_RUST, step(0.50, t)) * ring;
		float line_f = exp(-abs(ndc.y) * 140.0) * swap_flash * 0.55;
		col += mix(COL_PALE, COL_RUST, 0.35) * line_f;
		float in_env = smoothstep(0.0, 0.05, t);
		col *= in_env;
	} else if (card_mode == 3) {
		// WHEN THE LIGHT DIES... / IT WAKES. — monochrome dying ring -> fracture line at t=0.30 (f=36)!
		float snap = step(0.30, t);
		float snap_flash = exp(-pow((t - 0.30) / 0.022, 2.0));
		float r = length(ndc);
		float shrink_r = mix(0.66, 0.24, smoothstep(0.0, 0.29, t));
		float dying_ring = exp(-pow(abs(r - shrink_r) * 42.0, 1.5)) * (1.0 - snap) * mix(0.30, 0.08, smoothstep(0.06, 0.29, t));
		col = COL_ABYSS + COL_PALE * dying_ring;
		float wake_noise = (value_noise3(vec3(ndc.x * 12.0, 3.7, seed_val * 0.01)) - 0.5) * 0.016;
		float wake_line = exp(-abs(ndc.y - 0.04 - wake_noise) * 110.0) * snap * (0.14 + 0.58 * snap_flash);
		col += mix(COL_RUST, COL_PALE, 0.32 * snap_flash) * wake_line;
		float wake_glow = exp(-r * r * 2.2) * snap * 0.08 * (0.6 + 0.4 * sin(t * 20.0));
		col += COL_RUST * wake_glow;
		float in_env = smoothstep(0.0, 0.04, t);
		col *= in_env;
	} else if (card_mode == 4) {
		// THE LOST HUSK — Eclipse Emblem + Twin Diagonal/Horizontal Slashes + Ossuary Vault
		float part_y = abs(ndc.y) - rift_open * 0.12;
		float smoke_a = fbm3(vec3(ndc.x * 1.15 - t * 0.16, part_y * 1.5, t * 0.42 + seed_val * 0.004));
		float smoke_b = fbm3(vec3(ndc.x * 2.1 + t * 0.12, ndc.y * 2.1 - t * 0.06, t * 0.58 + 11.7));
		float smoke = clamp(smoke_a * 0.65 + smoke_b * 0.35, 0.0, 1.0);
		float bank_mask = smoothstep(0.08, 0.72, abs(ndc.y)) * 0.85 + 0.15;
		vec3 fog_tint = mix(COL_PLUM, mix(COL_OXBLOOD, COL_VERDIGRIS, 0.48), smoke);
		vec3 fog_col = mix(COL_ABYSS, fog_tint * 0.46, smoke * bank_mask * (0.35 + 0.65 * rift_open));
		fog_col += mix(COL_CYAN, COL_RUST, clamp(ndc.x * 0.35 + 0.5, 0.0, 1.0)) * min(hg * 0.065, 0.18) * (0.14 + slash_flare * 0.55);
		col = mix(fog_col, col, clamp(trans, 0.0, 1.0));

		// Iconic Eclipse Motif centered delicately behind title lock
		vec2 ec_p = ndc - vec2(0.0, 0.05);
		float ec_r = length(ec_p);
		float ec_vis = smoothstep(0.04, 0.16, t) * (1.0 - smoothstep(0.84, 0.93, t));
		float ec_rad = 0.56 + 0.006 * sin(t * 9.0);
		float ec_ring = exp(-pow(abs(ec_r - ec_rad) * 58.0, 1.45)) * 0.38;
		float ec_inner_shadow = smoothstep(ec_rad - 0.03, ec_rad - 0.005, ec_r);
		float ec_corona_angle = atan(ec_p.y, ec_p.x);
		float ec_corona = (0.55 + 0.45 * sin(ec_corona_angle * 2.0 + t * 0.8)) * exp(-max(ec_r - ec_rad, 0.0) * 6.8) * ec_inner_shadow * 0.16;
		vec3 ec_col = mix(COL_CYAN, COL_RUST, smoothstep(-0.35, 0.35, ec_p.x));
		col += (ec_col * ec_ring + mix(COL_PALE, ec_col, 0.55) * ec_corona) * ec_vis;
		// Punch sharp obsidian disc inside eclipse so typography owns maximum contrast
		float inner_disc = 1.0 - smoothstep(ec_rad - 0.05, ec_rad - 0.005, ec_r);
		col = mix(col, COL_ABYSS, inner_disc * 0.52 * ec_vis);

		// Twin razor-sharp slashes synced to f=0 (L->R cyan) and f=7 (R->L oxblood) — hot right from f=0!
		float sw_c = smoothstep(0.00, 0.070, t + 0.012);
		float sw_r = smoothstep(0.012, 0.092, t);
		float c_tip = mix(-aspect * 1.15, aspect * 1.15, sw_c);
		float r_start = mix(aspect * 1.15, -aspect * 1.15, sw_r);
		float slash_active = smoothstep(-0.005, 0.004, t) * (1.0 - smoothstep(0.075, 0.16, t));
		float whisper_edge = smoothstep(0.75, 1.42, abs(ndc.x)) * (1.0 - smoothstep(0.78, 0.92, t));
		vec2 fil_c = silkFilament(ndc, -aspect * 1.15, c_tip, 0.018, -0.028, 0.036, 0.032, seed_val * 0.09 + 3.1, 1.25);
		vec2 fil_r = silkFilament(ndc, r_start, aspect * 1.15, -0.018, 0.028, -0.034, 0.034, seed_val * 0.13 + 7.9, 1.25);
		vec3 slash_rgb = COL_CYAN * (fil_c.x * (slash_active * 1.18 + whisper_edge * 0.14) + fil_c.y * slash_active * 0.85);
		slash_rgb += COL_RUST * (fil_r.x * (slash_active * 1.18 + whisper_edge * 0.20) + fil_r.y * slash_active * 0.92);
		slash_rgb += mix(COL_PALE, COL_CYAN, 0.35) * max(fil_c.x - 0.95, 0.0) * slash_active * 0.65;
		col += slash_rgb * filament_strength;

		// Subtle center contrast scrim after slashes clear so #D8E4DE serif locks razor-clean
		float text_band = smoothstep(0.56, 0.16, abs(ndc.y));
		float scrim_on = smoothstep(0.06, 0.16, t);
		col *= mix(1.0, 1.0 - clamp(center_dim, 0.0, 0.85), text_band * scrim_on);

		// Sparse outer ash & oxblood embers
		float ember_env = smoothstep(0.06, 0.20, t) * (1.0 - smoothstep(0.84, 0.93, t));
		float ember_r = sporeMotes(ndc, vec2(-t * 0.06, -t * 0.22), 9.5, 0.92, seed_val + 5.0);
		float ember_c = sporeMotes(ndc, vec2(t * 0.05, -t * 0.16), 13.0, 0.95, seed_val + 29.0);
		float outer_w = mix(0.10, 1.0, clamp(smoothstep(0.24, 0.72, abs(ndc.y)) + smoothstep(0.72, 1.35, abs(ndc.x)), 0.0, 1.0));
		col += (COL_RUST * ember_r * 0.95 + COL_CYAN * ember_c * 0.62) * outer_w * ember_env;
	}

	// Restrained flash accent
	if (card_mode == 4) {
		col += mix(COL_CYAN, COL_RUST, 0.42) * clamp(flash_amount, 0.0, 1.0) * 0.18;
	}

	// Deep ossuary radial vignette
	float vig = smoothstep(1.62, 0.24, length(ndc * vec2(0.74, 1.0)));
	col *= mix(0.22, 1.0, vig);

	// Subtle temporal cinema film grain (very light, never muddy)
	float grain = (ign(q_px + vec2(floor(t * 240.0) * 13.7, floor(t * 240.0) * 7.3)) - 0.5) * 0.014;
	col = max(col + vec3(grain), vec3(0.0));

	// Tone compression & fine 4K ordered Bayer quantization
	col = col / (col + vec3(0.88));
	col = clamp(col, vec3(0.0), vec3(1.0));
	float b = bayer4x4(ivec2(q_px)) - 0.5;
	const float HD_LEVELS = 32.0;
	col = max(floor(col * HD_LEVELS + b * 0.48 + 0.5) / HD_LEVELS, vec3(0.0));
	col = mix(COL_ABYSS, col, 0.97);

	// Enforce dead black fade-out tail on card 4 (f390..420 -> 0.867..0.933, pure black f420..449)
	if (card_mode == 4) {
		float out_env = 1.0 - smoothstep(0.866, 0.933, t);
		col = mix(COL_ABYSS, col, out_env);
	}

	COLOR = vec4(col, 1.0);
}
