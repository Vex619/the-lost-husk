shader_type canvas_item;
// 60fps @ 720p iGPU (~4-6 ms at quality_steps=36; offline 4K60 capture via --write-movie).
// 4K Bayer guidance: pixel_size=6.0 -> retro 2px-at-720p density @ 3840x2160;
//                    pixel_size=4.0 -> crisp 4K cinema pixel grid;
//                    pixel_size=3.0 -> fine high-def ordered dither.
// Tier A pure-math 3D SDF title/intertitle card renderer for The Lost Husk trailer.
// Visual Bible 02: Sadistic Oxblood & Corpse-Fog quantized through 4x4 Bayer matrix.

// === EXPLICIT PARAMETERS ===
uniform int card_mode = 0;            // 0=cold open filament, 1=assimilation core, 2=triple seals, 3=storm arch, 4=luminous title slash, 5=whispered mist coda
uniform float progress = 0.0;         // normalized [0, 1] clip progression
uniform int quality_steps = 44;       // bounded raymarch steps [16..64]
uniform float pixel_size = 2.0;       // pixel-grid snap factor [1..6] (4K: 3.0 fine, 4.0 crisp, 6.0 retro)
uniform float fog_density = 0.055;    // base extinction sigma_0
uniform float fog_falloff = 0.22;     // height-exponential falloff k
uniform float scatter_g = 0.74;       // Henyey-Greenstein anisotropy g
uniform vec4 accent_color : source_color = vec4(0.22, 0.96, 1.0, 1.0);
uniform float flash_amount = 0.0;     // lightning/impact flash [0..1]
uniform float seed_val = 777.0;       // deterministic seed offset
// Optional 4K trailer polish controls (safe defaults; backwards-compatible)
uniform float filament_strength = 1.0; // scales silk-filament & slash energy (modes 0, 4)
uniform float center_dim = 0.68;       // central typography contrast band attenuation (modes 4, 5)

const float PI_VAL = 3.14159265359;
const float MAX_DIST = 26.0;
const float HIT_EPS = 0.0025;

// Visual Bible 02 key anchors
const vec3 COL_ABYSS = vec3(0.016, 0.012, 0.020);     // #040305
const vec3 COL_PLUM = vec3(0.086, 0.043, 0.055);      // #160B0E
const vec3 COL_OXBLOOD = vec3(0.251, 0.086, 0.094);   // #401618
const vec3 COL_RUST = vec3(0.651, 0.204, 0.204);      // #A63434
const vec3 COL_VERDIGRIS = vec3(0.196, 0.259, 0.231); // #32423B
const vec3 COL_BONE = vec3(0.490, 0.522, 0.482);      // #7D857B
const vec3 COL_FOG = vec3(0.553, 0.620, 0.569);       // #8D9E91
const vec3 COL_PALE = vec3(0.847, 0.894, 0.871);      // #D8E4DE
const vec3 COL_CYAN = vec3(0.220, 0.961, 1.000);      // #38F5FF

// === HASHING & PROCEDURAL NOISE ===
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
	float nxy0 = mix(nx00, nx10, u.y);
	float nxy1 = mix(nx01, nx11, u.y);
	return mix(nxy0, nxy1, u.z);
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

// === VOLUMETRICS, DITHERING & PBR ===
float ign(vec2 px) {
	return fract(52.9829189 * fract(dot(px, vec2(0.06711056, 0.00583715))));
}

float bayer4x4(ivec2 p) {
	int x = p.x & 3;
	int y = p.y & 3;
	int idx = x + y * 4;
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

// Exact lower-endpoint-factored height-exponential fog transmittance with Taylor guard
float heightFogTransmittance(vec3 ro, vec3 rd, float dist, float sigma0, float k, float y0) {
	float dy = rd.y * dist;
	float h0 = ro.y - y0;
	float h1 = h0 + dy;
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

float lightningIntensity(vec2 uv, float crack_phase, float bolt_seed, float width_scale) {
	float y = uv.y;
	float disp = 0.0;
	float amp = 0.14;
	float freq = 3.2;
	for (int i = 0; i < 4; i++) {
		float seg = floor(y * freq + bolt_seed);
		float frac_y = fract(y * freq + bolt_seed);
		float n0 = hash11(seg + bolt_seed * 17.3 + float(i) * 31.1) * 2.0 - 1.0;
		float n1 = hash11(seg + 1.0 + bolt_seed * 17.3 + float(i) * 31.1) * 2.0 - 1.0;
		disp += amp * mix(n0, n1, smoothstep(0.0, 1.0, frac_y));
		amp *= 0.48;
		freq *= 2.17;
	}
	float dx = abs(uv.x - disp);
	float core = exp(-dx * 85.0 / max(width_scale, 0.25));
	float halo = exp(-dx * 13.0 / max(width_scale, 0.25)) * 0.42;
	float env = smoothstep(-0.95, -0.35, y) * smoothstep(0.95, 0.25, y);
	return (core + halo) * env * clamp(crack_phase, 0.0, 1.5);
}

// Swept luminous silk-filament returning vec2(core_and_halo, wide_spill)
vec2 silkFilament(vec2 p, float x_from, float x_to, float y_offset, float slope, float bow, float crack_amp, float crack_seed, float sharpness) {
	float head = clamp(x_to, -2.5, 2.5);
	float tail = clamp(x_from, -2.5, 2.5);
	float span_min = min(head, tail);
	float span_max = max(head, tail);
	float norm_x = clamp((p.x + 1.8) / 3.6, 0.0, 1.0);
	float crack = (value_noise3(vec3(p.x * 5.2, crack_seed, crack_seed * 0.37)) - 0.5) * crack_amp;
	float crack_fine = (value_noise3(vec3(p.x * 16.5, crack_seed + 9.4, 2.1)) - 0.5) * (crack_amp * 0.36);
	float arch = sin(norm_x * PI_VAL) * bow;
	float y_curve = y_offset + p.x * slope + arch + crack + crack_fine;
	float dy = abs(p.y - y_curve);
	float dx_out = max(max(span_min - p.x, p.x - span_max), 0.0);
	float seg_dist = length(vec2(dx_out * 1.15, dy));
	// Taper hairline gracefully at both outer edges
	float edge_taper = smoothstep(0.0, 0.28, norm_x) * smoothstep(1.0, 0.72, norm_x);
	float tip_dist = length(vec2(p.x - head, p.y - (y_offset + head * slope + sin(clamp((head + 1.8) / 3.6, 0.0, 1.0) * PI_VAL) * bow)));
	float core = exp(-seg_dist * (190.0 * sharpness)) * (0.48 + 0.52 * edge_taper);
	float tight = exp(-seg_dist * (30.0 * sharpness)) * 0.34 * (0.35 + 0.65 * edge_taper);
	float spark = exp(-tip_dist * 34.0) * 0.75 + exp(-tip_dist * 9.5) * 0.16;
	float spill = exp(-seg_dist * 6.2) * 0.15;
	return vec2(core + tight + spark * 0.45, spill + exp(-tip_dist * 4.5) * 0.08);
}

// Sparse drifting ash/ember motes anchored to pixel grid for crisp 4K clarity
float sporeMotes(vec2 ndc, vec2 drift, float grid_scale, float mote_thresh, float t_seed) {
	vec2 gp = (ndc + drift) * grid_scale;
	vec2 cell = floor(gp);
	vec2 f = fract(gp) - 0.5;
	float r = hash21(cell + vec2(t_seed * 0.13, t_seed * 0.29));
	if (r < mote_thresh) {
		return 0.0;
	}
	vec2 jitter = vec2(hash21(cell + 17.3), hash21(cell + 43.7)) - 0.5;
	float d = length(f - jitter * 0.62);
	float twinkle = 0.55 + 0.45 * sin(t_seed * 3.1 + r * 52.0);
	float size = mix(0.10, 0.22, (r - mote_thresh) / max(1.0 - mote_thresh, 0.01));
	float core = smoothstep(size, size * 0.20, d);
	float halo = exp(-d * 6.5) * 0.38 * smoothstep(0.48, 0.14, d);
	return (core + halo) * twinkle;
}

// === SDF PRIMITIVES & SCENE ===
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

// Exact-distance Gothic pointed ossuary rib arch profile in XY
float sdPointedArch2D(vec2 p, float span, float c_offset, float y_base, float half_thick) {
	float R = span + c_offset;
	float dy = max(p.y - y_base, 0.0);
	float d = abs(length(vec2(abs(p.x) + c_offset, dy)) - R) - half_thick;
	return d;
}

// Returns vec2(dist, mat_id): 0=stone/oxblood, 1=iron/verdigris, 2=core/emissive, 3=bone/rib
vec2 mapScene(vec3 p) {
	float t = progress;
	float res_d = 100.0;
	float res_m = 0.0;

	if (card_mode == 0) {
		// Mode 0: Deep recessed subterranean shaft rings (dark negative space, zero bars/silhouettes)
		float radial = 4.9 - length(p.xy);
		float wall_n = (fbm3(p * 0.38 + vec3(0.0, 0.0, seed_val * 0.01)) - 0.5) * 0.30;
		res_d = radial + wall_n;
		res_m = 0.0;

		vec3 rp = p;
		rp.z = mod(rp.z + 1.9, 3.8) - 1.9;
		float rib = abs(length(rp.xy) - 4.48) - 0.14;
		float rib_clip = max(rib, abs(rp.z) - 0.26);
		if (rib_clip < res_d) { res_d = rib_clip; res_m = 1.0; }

		// Faint distant ossuary ring far down the bore
		float deep_ring = sdTorus((p - vec3(0.0, 0.0, -13.5)).xzy, vec2(2.65, 0.12));
		if (deep_ring < res_d) { res_d = deep_ring; res_m = 3.0; }
	} else if (card_mode == 1) {
		// Mode 1: Rotating organic assimilation core (fused carapace spheres + fractured ribs)
		vec3 q = p - vec3(0.0, 0.0, -5.2);
		q.xz = rot2(t * 1.3 + 0.4) * q.xz;
		q.xy = rot2(sin(t * 3.14159) * 0.25) * q.xy;
		float pulse = 0.12 * sin(t * 12.0 + q.y * 2.1);
		float disp = (ridged_fbm3(q * 1.45 + vec3(seed_val * 0.02)) - 0.45) * 0.36;
		float core = length(q) - (1.28 + pulse) + disp;
		float lobe1 = length(q - vec3(1.15, 0.42, 0.25)) - 0.58 + disp * 0.7;
		float lobe2 = length(q - vec3(-1.05, -0.52, -0.35)) - 0.62 + disp * 0.7;
		float mass = smin(smin(core, lobe1, 0.45), lobe2, 0.45);
		res_d = mass;
		res_m = 0.0;

		float cage1 = sdTorus(q * 1.0, vec2(2.05, 0.09));
		vec3 q2 = q;
		q2.yz = rot2(1.1 + t * 0.8) * q2.yz;
		float cage2 = sdTorus(q2, vec2(2.38, 0.07));
		float cages = min(cage1, cage2);
		if (cages < res_d) { res_d = cages; res_m = 2.0; }

		float back = p.z + 11.5;
		if (back < res_d) { res_d = back; res_m = 1.0; }
	} else if (card_mode == 2) {
		// Mode 2: Three interlocking iron seal rings locking a dark subterranean bore
		vec3 q = p - vec3(0.0, 0.0, -5.8);
		vec3 r1 = q;
		r1.yz = rot2(1.5708 + t * 0.6) * r1.yz;
		float seal1 = sdTorus(r1, vec2(2.15, 0.14));

		vec3 r2 = q;
		r2.xy = rot2(0.75 - t * 0.9) * r2.xy;
		r2.yz = rot2(1.15) * r2.yz;
		float seal2 = sdTorus(r2, vec2(1.62, 0.13));

		vec3 r3 = q;
		r3.xz = rot2(-0.5 + t * 1.2) * r3.xz;
		r3.yz = rot2(1.42) * r3.yz;
		float seal3 = sdTorus(r3, vec2(1.08, 0.12));

		float seals = min(min(seal1, seal2), seal3);
		res_d = seals;
		res_m = 1.0;

		// Subtle recessed chamber floor + walls
		float wall = 4.6 - length(p.xy);
		if (wall < res_d) { res_d = wall; res_m = 0.0; }

		// Center locking spire
		float spire = sdCylinder(q, 0.35, 0.42);
		if (spire < res_d) { res_d = spire; res_m = 2.0; }
	} else if (card_mode == 3) {
		// Mode 3: Jagged containment arch framed against storm fog & blood-rust rim
		vec3 q = p - vec3(0.0, -0.35, -5.4);
		float arch_outer = sdTorus(q.xzy, vec2(2.75, 0.42));
		float arch_cut = max(arch_outer, -(q.y + 0.55));
		float left_p = sdBox(q - vec3(-2.72, -1.5, 0.0), vec3(0.45, 2.2, 0.55));
		float right_p = sdBox(q - vec3(2.72, -1.5, 0.0), vec3(0.45, 2.2, 0.55));
		float arch = smin(arch_cut, min(left_p, right_p), 0.25);
		arch += (ridged_fbm3(q * 1.3 + vec3(seed_val * 0.03)) - 0.5) * 0.18;
		res_d = arch;
		res_m = 0.0;

		// Seven ribbed bone teeth along inner arch rim
		for (int i = 0; i < 7; i++) {
			float ang = mix(0.28, 2.86, float(i) / 6.0);
			vec3 tp = q - vec3(cos(ang) * 2.28, sin(ang) * 2.28, 0.0);
			float tooth = length(tp) - 0.14;
			if (tooth < res_d) { res_d = tooth; res_m = 2.0; }
		}

		float floor_d = p.y + 2.55;
		if (floor_d < res_d) { res_d = floor_d; res_m = 1.0; }
	} else if (card_mode == 4) {
		// Mode 4: Grand subterranean ossuary rib-gate in deep parallax (open dark center, zero vertical slit)
		vec3 q = p - vec3(0.0, -0.35, -7.8);

		// Flanking monumental stone piers outside the central typography block
		float pier_l = sdBox(q - vec3(-4.55, -0.35, 0.0), vec3(0.68, 4.1, 0.82));
		float pier_r = sdBox(q - vec3(4.55, -0.35, 0.0), vec3(0.68, 4.1, 0.82));
		float base_l = sdBox(q - vec3(-4.55, -3.55, 0.25), vec3(1.05, 0.52, 1.15));
		float base_r = sdBox(q - vec3(4.55, -3.55, 0.25), vec3(1.05, 0.52, 1.15));
		float gate = smin(min(pier_l, pier_r), min(base_l, base_r), 0.30);
		gate += (ridged_fbm3(q * 0.72 + vec3(seed_val * 0.017)) - 0.5) * 0.12;
		res_d = gate;
		res_m = 0.0;

		// Repeated Gothic ossuary rib vaults receding into the dark nave
		vec3 rp = q;
		rp.z = mod(rp.z + 1.85, 3.7) - 1.85;
		float arch_2d = sdPointedArch2D(rp.xy, 4.42, 2.75, -0.25, 0.24);
		float rib_slab = max(arch_2d, abs(rp.z) - 0.28);
		float rib_back_clip = max(rib_slab, q.z - 2.6);
		if (rib_back_clip < res_d) { res_d = rib_back_clip; res_m = 3.0; }

		// Secondary recessed inner rib curve framing the top vaulted crown
		float arch_in = sdPointedArch2D(rp.xy, 3.78, 2.35, 0.45, 0.13);
		float inner_rib = max(max(arch_in, abs(rp.z) - 0.16), q.z - 1.2);
		inner_rib = max(inner_rib, -rp.y + 0.55);
		if (inner_rib < res_d) { res_d = inner_rib; res_m = 3.0; }

		// Flanking suspended iron chains outside center band
		float chain_l = sdCylinder(q - vec3(-5.95, 1.0, 1.4), 3.6, 0.065);
		float chain_r = sdCylinder(q - vec3(5.95, 1.0, 1.4), 3.6, 0.065);
		float chain_in_l = sdCylinder(q - vec3(-3.35, 2.35, 0.8), 1.75, 0.045);
		float chain_in_r = sdCylinder(q - vec3(3.35, 2.35, 0.8), 1.75, 0.045);
		float chains = min(min(chain_l, chain_r), min(chain_in_l, chain_in_r));
		if (chains < res_d) { res_d = chains; res_m = 1.0; }

		// Deep dark subterranean cistern floor
		float floor_d = p.y + 4.05;
		if (floor_d < res_d) { res_d = floor_d; res_m = 1.0; }
	} else {
		// Mode 5: Quiet far-recessed abyssal vault & dark floor for Whispered Mist Coda
		float floor_d = p.y + 4.35;
		float cavern_arch = 11.5 - length(vec2(p.x * 0.72, p.y - 0.8));
		res_d = min(floor_d, max(cavern_arch, -p.z - 22.0));
		res_m = (floor_d < cavern_arch) ? 1.0 : 0.0;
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
	for (int i = 1; i <= 5; i++) {
		float h = 0.12 * float(i);
		float d = mapScene(p + n * h).x;
		occ += (h - d) * sca;
		sca *= 0.65;
	}
	return clamp(1.0 - 2.1 * occ, 0.0, 1.0);
}

void fragment() {
	float p_sz = max(pixel_size, 1.0);
	vec2 res = vec2(1.0) / max(SCREEN_PIXEL_SIZE, vec2(1e-5));
	vec2 q_px = floor(UV * res / p_sz);
	vec2 q_uv = (q_px * p_sz + 0.5 * p_sz) / res;
	vec2 ndc = q_uv * 2.0 - 1.0;
	ndc.y = -ndc.y; // Godot canvas_item UV.y=0 is top; flip so +Y is world/screen up
	float aspect = res.x / max(res.y, 1.0);
	ndc.x *= aspect;

	float t = clamp(progress, 0.0, 1.0);

	// Deterministic slow camera dolly per card mode
	float drift_z = -t * 0.65;
	if (card_mode == 0) {
		drift_z = -t * 1.15;
	} else if (card_mode == 4) {
		drift_z = -t * 0.52;
	} else if (card_mode == 5) {
		drift_z = -t * 0.35;
	}
	float sway_x = sin(t * PI_VAL + float(card_mode) * 1.1) * ((card_mode == 5) ? 0.08 : 0.16);
	vec3 ro = vec3(sway_x, (card_mode == 3) ? -0.15 : 0.08, 1.65 + drift_z);
	vec3 rd = normalize(vec3(ndc.x * 0.88, ndc.y * 0.88, -1.45));

	// Bounded raymarch (hard cap 64)
	int steps = clamp(quality_steps, 16, 64);
	float t_dist = 0.15 + ign(q_px) * 0.12;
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
		t_dist += max(m.x * 0.88, 0.03);
		if (t_dist > MAX_DIST) break;
	}

	vec3 key_dir = normalize(vec3(0.28, 0.62, 0.72));
	vec3 rim_dir = normalize(vec3(-0.45, -0.15, -0.88));
	vec3 acc = accent_color.rgb;
	vec3 col = mix(COL_ABYSS, COL_PLUM, clamp(0.45 - ndc.y * 0.35, 0.0, 1.0));
	if (card_mode == 0 || card_mode == 5) {
		col = COL_ABYSS;
	} else if (card_mode == 4) {
		col = mix(COL_ABYSS, COL_PLUM * 0.45, clamp(0.25 + ndc.y * 0.25, 0.0, 1.0));
	}

	// Precompute mode-4 slash timing so geometry grazing light matches the filament reveal
	float slash_flare = 0.0;
	float rift_open = 0.0;
	if (card_mode == 4) {
		float flare_d = (t - 0.13) / 0.055;
		float auto_flare = exp(-(flare_d * flare_d)) * 0.92;
		slash_flare = max(auto_flare, clamp(flash_amount, 0.0, 1.0));
		rift_open = smoothstep(0.05, 0.32, t);
	}

	// Precompute mode-0 reveal envelope so shaft rings barely breathe out of pure #040305
	float cold_open_breath = 0.0;
	if (card_mode == 0) {
		cold_open_breath = smoothstep(0.06, 0.40, t) * (1.0 - smoothstep(0.82, 1.0, t) * 0.55);
	}

	if (hit_mat >= 0.0) {
		vec3 N = calcNormal(hit_pos);
		vec3 V = -rd;
		float ao = calcAO(hit_pos, N);

		vec3 albedo = COL_OXBLOOD;
		float metallic = 0.12;
		float roughness = 0.78;
		vec3 emit = vec3(0.0);

		if (hit_mat > 2.5) {
			albedo = COL_BONE * (card_mode == 4 ? 0.52 : 0.65);
			metallic = 0.05;
			roughness = 0.72;
		} else if (hit_mat > 1.5) {
			albedo = acc * 0.85;
			metallic = 0.35;
			roughness = 0.35;
			emit = acc * 0.72;
		} else if (hit_mat > 0.5) {
			albedo = mix(COL_VERDIGRIS, COL_PLUM, 0.45);
			metallic = 0.72;
			roughness = 0.42;
		} else {
			float grain = fbm3(hit_pos * 2.2);
			albedo = mix(COL_PLUM, COL_OXBLOOD, grain * 0.85);
			metallic = 0.10;
			roughness = clamp(0.68 + grain * 0.24, 0.35, 0.95);
		}

		if (card_mode == 0) {
			// Restrained cyan grazing light barely breathing across recessed rings
			vec3 l_col = mix(COL_VERDIGRIS, COL_CYAN, 0.65) * (0.34 + cold_open_breath * 0.72);
			vec3 r_col = COL_OXBLOOD * (0.16 + cold_open_breath * 0.28);
			vec3 lit = pbrDirect(N, V, normalize(vec3(0.0, 0.18, 0.98)), l_col, albedo * 0.46, metallic, roughness);
			lit += pbrDirect(N, V, rim_dir, r_col, albedo * 0.35, metallic, roughness);
			lit += albedo * COL_VERDIGRIS * 0.045 * ao;
			col = mix(COL_ABYSS, lit * ao, cold_open_breath);
		} else if (card_mode == 4) {
			// Deep cathedral ossuary rib-gate dimly grazed by twin cyan & oxblood slash light
			float pulse = 0.86 + 0.14 * sin(t * 9.5);
			float flank_lift = 0.72 + 0.65 * smoothstep(1.9, 4.9, abs(hit_pos.x)) + 0.35 * smoothstep(0.9, 3.2, hit_pos.y);
			vec3 cyan_rad = COL_CYAN * (0.95 * rift_open * pulse + slash_flare * 1.75) * flank_lift;
			vec3 rust_rad = COL_RUST * (0.88 * rift_open * pulse + slash_flare * 1.55) * flank_lift;
			vec3 lit = pbrDirect(N, V, normalize(vec3(-0.62, 0.35, 0.70)), cyan_rad, albedo, metallic, roughness);
			lit += pbrDirect(N, V, normalize(vec3(0.62, -0.18, 0.76)), rust_rad, albedo, metallic, roughness);
			// Soft upward cathedral rib fill so pointed Gothic arches frame the title silhouette clearly
			lit += pbrDirect(N, V, normalize(vec3(0.0, -0.78, 0.62)), mix(COL_VERDIGRIS, COL_BONE, 0.45) * (0.62 * rift_open + 0.65 * slash_flare), albedo, metallic, roughness);
			lit += albedo * COL_VERDIGRIS * (0.22 * rift_open + 0.16 * slash_flare) * ao;
			// Fade depth gently so distant ribs dissolve into darkness
			float depth_dim = exp(-max(t_dist - 7.8, 0.0) * 0.125);
			col = (lit * ao) * depth_dim;
		} else if (card_mode == 5) {
			// Near-black ambient grounding only; mist carries the mood
			vec3 lit = pbrDirect(N, V, key_dir, COL_VERDIGRIS * 0.22, albedo * 0.28, metallic, roughness);
			col = mix(COL_ABYSS, lit * ao * 0.42, 0.85);
		} else {
			vec3 lit = pbrDirect(N, V, key_dir, mix(COL_FOG, acc, 0.42) * 1.45, albedo, metallic, roughness);
			lit += pbrDirect(N, V, rim_dir, mix(COL_RUST, acc, 0.5) * 1.15, albedo, metallic, roughness);
			lit += albedo * COL_VERDIGRIS * 0.35 * ao;
			col = (lit * ao) + emit;
		}
	}

	// Single-scattering analytical height fog & Henyey-Greenstein lobe
	float fog_d = min(t_dist, MAX_DIST);
	float trans = heightFogTransmittance(ro, rd, fog_d, fog_density, fog_falloff, -2.5);
	float hg = phaseHG(dot(rd, normalize(vec3(0.0, 0.25, -1.0))), scatter_g);

	if (card_mode == 0) {
		// Abyssal blackness with barely-breathing cyan/verdigris volumetric mist around center depth
		float oz_lift = fbm3(vec3(ndc * 1.45 - vec2(t * 0.25, 0.0), t * 0.4 + seed_val * 0.003));
		float center_haze = exp(-dot(ndc * vec2(0.55, 1.35), ndc * vec2(0.55, 1.35)));
		vec3 fog_col = mix(COL_ABYSS, mix(COL_VERDIGRIS, COL_CYAN, 0.22), clamp(oz_lift * 0.28 * center_haze * cold_open_breath, 0.0, 0.35));
		fog_col += COL_CYAN * min(hg * 0.025, 0.06) * cold_open_breath;
		col = mix(fog_col, col, clamp(trans, 0.0, 1.0));
	} else if (card_mode == 4) {
		// Volumetric smoke/spores parted slightly upward & downward by the horizontal slash
		float part_y = abs(ndc.y) - rift_open * 0.14;
		float smoke_a = fbm3(vec3(ndc.x * 1.15 - t * 0.18, part_y * 1.55, t * 0.48 + seed_val * 0.004));
		float smoke_b = fbm3(vec3(ndc.x * 2.15 + t * 0.14, ndc.y * 2.2 - t * 0.08, t * 0.65 + 11.7));
		float smoke = clamp(smoke_a * 0.65 + smoke_b * 0.35, 0.0, 1.0);
		float bank_mask = smoothstep(0.05, 0.72, abs(ndc.y)) * 0.85 + 0.15;
		vec3 fog_tint = mix(COL_PLUM, mix(COL_OXBLOOD, COL_VERDIGRIS, 0.48), smoke);
		vec3 fog_col = mix(COL_ABYSS, fog_tint * 0.55, smoke * bank_mask * (0.38 + 0.62 * rift_open));
		fog_col += mix(COL_CYAN, COL_RUST, clamp(ndc.x * 0.35 + 0.5, 0.0, 1.0)) * min(hg * 0.075, 0.22) * (0.18 + slash_flare * 0.65);
		col = mix(fog_col, col, clamp(trans, 0.0, 1.0));
	} else if (card_mode == 5) {
		// Slow drifting left-to-right subterranean corpse-fog layers over #040305
		float f_far = fbm3(vec3(ndc.x * 0.85 - t * 0.34, ndc.y * 1.25 + 0.2, t * 0.22 + seed_val * 0.002));
		float f_mid = fbm3(vec3(ndc.x * 1.45 - t * 0.58 + 7.3, ndc.y * 1.85 - 0.15, t * 0.36 + 3.1));
		float f_low = fbm3(vec3(ndc.x * 2.10 - t * 0.85 + 19.1, ndc.y * 2.6 + 0.9, t * 0.44 + 8.7));
		float low_band = smoothstep(0.28, -0.95, ndc.y);
		float mid_band = smoothstep(0.85, -0.25, ndc.y) * smoothstep(-1.15, -0.35, ndc.y);
		float mist_density = f_far * 0.44 * mid_band + f_mid * 0.56 * smoothstep(0.62, -0.58, ndc.y) + f_low * 0.72 * low_band;
		vec3 mist_col = mix(COL_ABYSS, mix(COL_VERDIGRIS, COL_FOG, 0.48), clamp(mist_density * 0.62, 0.0, 0.78));
		// Ultra-subtle slanted volumetric shaft descending from upper-left
		float shaft_x = ndc.x + 0.42 - (ndc.y - 0.65) * 0.38;
		float shaft_cone = exp(-shaft_x * shaft_x * 4.6) * smoothstep(-0.92, 0.78, ndc.y);
		float shaft_striation = 0.66 + 0.34 * ridged_fbm3(vec3(shaft_x * 4.5 - t * 0.15, ndc.y * 0.8, t * 0.25));
		float shaft_glow = shaft_cone * shaft_striation * (0.34 + 0.66 * min(hg * 0.26, 0.70));
		mist_col += mix(COL_VERDIGRIS, COL_CYAN, 0.42) * shaft_glow * 0.35;
		col = mix(mist_col, col, clamp(trans * 0.22, 0.0, 1.0));
	} else {
		float oz_lift = fbm3(vec3(ndc * 1.7, t * 0.55 + seed_val * 0.003));
		vec3 fog_col = mix(COL_PLUM, mix(COL_VERDIGRIS, COL_FOG, 0.42), clamp(oz_lift * 0.85 + hg * 0.35, 0.0, 1.0));
		fog_col += acc * min(hg * 0.16, 0.45);
		col = mix(fog_col, col, clamp(trans, 0.0, 1.0));
	}

	// === HERO PROCEDURAL OVERLAYS PER MODE ===
	if (card_mode == 0) {
		// Cold Open: Razor-sharp Silksong-inspired horizontal-to-diagonal #38F5FF filament reveal
		float sweep_u = smoothstep(0.06, 0.54, t);
		float x_tip = mix(-aspect * 1.12, aspect * 1.12, sweep_u);
		float x_tail = mix(-aspect * 1.12, -aspect * 0.88, smoothstep(0.18, 0.82, t));
		float fade_env = smoothstep(0.03, 0.10, t) * (1.0 - smoothstep(0.84, 0.99, t) * 0.82);
		float f_calm = mix(1.0, 0.38, smoothstep(0.55, 0.92, t));

		vec2 fil_main = silkFilament(ndc, x_tail, x_tip, -0.02, 0.115, 0.06, 0.045, seed_val * 0.07 + 1.3, 1.05);
		// Subtle secondary lantern-crack fork diverging gently near center
		float fork_u = smoothstep(0.26, 0.58, t);
		vec2 fil_fork = silkFilament(ndc, 0.02, mix(0.02, 0.82, fork_u), 0.01, -0.175, -0.025, 0.038, seed_val * 0.11 + 5.7, 1.35);

		vec3 cyan_col = mix(COL_CYAN, acc, 0.22);
		vec3 fil_rgb = cyan_col * (fil_main.x * 0.95 + fil_fork.x * 0.42 * fork_u);
		fil_rgb += COL_PALE * max(fil_main.x - 0.85, 0.0) * 0.85;
		fil_rgb += cyan_col * (fil_main.y * 0.72 + fil_fork.y * 0.25 * fork_u);
		col += fil_rgb * fade_env * f_calm * filament_strength;

		// Faint drifting spore-ash lit predominantly by the filament spill
		float mote_a = sporeMotes(ndc, vec2(-t * 0.09, -t * 0.16), 13.0, 0.80, seed_val + 2.0);
		float mote_b = sporeMotes(ndc, vec2(-t * 0.04, -t * 0.09), 21.0, 0.84, seed_val + 17.0);
		float fil_prox = clamp(fil_main.y * 4.4 + 0.24 * cold_open_breath, 0.0, 1.0);
		col += mix(COL_FOG, cyan_col, 0.58) * (mote_a * 0.30 + mote_b * 0.20) * fil_prox * fade_env;
	} else if (card_mode == 1) {
		float l_val = lightningIntensity(vec2(ndc.x * 0.9, ndc.y), 0.25 + flash_amount * 1.15, seed_val + floor(t * 10.0), 0.95);
		col += mix(acc, COL_PALE, 0.55) * l_val * 0.82;
	} else if (card_mode == 3) {
		float l_val = lightningIntensity(vec2(ndc.x * 0.85 + 0.1, ndc.y), 0.30 + flash_amount * 1.25, seed_val + 41.0 + floor(t * 12.0), 1.15);
		col += mix(COL_RUST, COL_PALE, 0.35) * l_val * 0.95;
	} else if (card_mode == 4) {
		// Twin horizontal razor-sharp slashes (cyan #38F5FF L->R, oxblood #A63434 R->L) over t=0.00..0.24
		float sw_c = smoothstep(0.01, 0.19, t);
		float sw_r = smoothstep(0.04, 0.22, t);
		float c_tip = mix(-aspect * 1.15, aspect * 1.15, sw_c);
		float r_start = mix(aspect * 1.15, -aspect * 1.15, sw_r);

		// Slash burns fiercely during reveal (0..0.24) then subsides into quiet outer whispers
		float slash_active = smoothstep(0.0, 0.03, t) * (1.0 - smoothstep(0.18, 0.28, t));
		float whisper_edge = smoothstep(0.68, 1.38, abs(ndc.x)) * (1.0 - smoothstep(0.75, 0.96, t) * 0.35);

		vec2 fil_c = silkFilament(ndc, -aspect * 1.15, c_tip, 0.012, -0.024, 0.042, 0.036, seed_val * 0.09 + 3.1, 1.15);
		vec2 fil_r = silkFilament(ndc, r_start, aspect * 1.15, -0.018, 0.028, -0.038, 0.038, seed_val * 0.13 + 7.9, 1.15);

		// Gate center-cross bloom burst right when twin slashes meet (zero premature line, zero vertical white slit)
		float cross_gate = smoothstep(0.085, 0.125, t) * (1.0 - smoothstep(0.19, 0.27, t));
		float h_bloom = exp(-abs(ndc.y) * 14.0) * exp(-ndc.x * ndc.x * 0.72) * slash_flare * cross_gate * 0.52;

		vec3 slash_rgb = COL_CYAN * (fil_c.x * (slash_active * 1.12 + whisper_edge * 0.16) + fil_c.y * slash_active * 0.92);
		slash_rgb += COL_RUST * (fil_r.x * (slash_active * 1.15 + whisper_edge * 0.24) + fil_r.y * slash_active * 1.02);
		slash_rgb += mix(COL_PALE, COL_CYAN, 0.35) * max(fil_c.x - 0.95, 0.0) * slash_active * 0.68;
		slash_rgb += mix(COL_CYAN, COL_RUST, 0.46) * h_bloom;
		col += slash_rgb * filament_strength;

		// Central typography contrast band: darken ndc.y in -0.35..0.35 AFTER slash clears so #D8E4DE serif dominates
		float text_band = smoothstep(0.60, 0.18, abs(ndc.y));
		float scrim_on = smoothstep(0.15, 0.28, t);
		col *= mix(1.0, 1.0 - clamp(center_dim, 0.0, 0.88), text_band * scrim_on);

		// Calm sparse pulsing oxblood & cyan embers holding across 0.24..0.85 (weighted toward outer wings & rising floor)
		float ember_env = smoothstep(0.14, 0.30, t) * (1.0 - smoothstep(0.88, 1.0, t) * 0.35);
		float ember_r = sporeMotes(ndc, vec2(-t * 0.08, -t * 0.24), 9.0, 0.92, seed_val + 5.0);
		float ember_c = sporeMotes(ndc, vec2(t * 0.06, -t * 0.18), 12.5, 0.95, seed_val + 29.0);
		float outer_weight = mix(0.12, 1.0, clamp(smoothstep(0.22, 0.72, abs(ndc.y)) + smoothstep(0.68, 1.32, abs(ndc.x)), 0.0, 1.0));
		float ember_pulse = 0.75 + 0.25 * sin(t * 14.0 + ndc.x * 1.9);
		col += (COL_RUST * ember_r * 1.15 + COL_CYAN * ember_c * 0.72) * outer_weight * ember_env * ember_pulse;
	} else if (card_mode == 5) {
		// Ultra-subtle dust drifting inside the diagonal mist shaft
		float mote_m = sporeMotes(ndc, vec2(-t * 0.14, -t * 0.05), 18.0, 0.88, seed_val + 11.0);
		float shaft_m_x = ndc.x + 0.42 - (ndc.y - 0.65) * 0.38;
		float shaft_m = exp(-(shaft_m_x * shaft_m_x) * 3.8);
		col += mix(COL_FOG, COL_CYAN, 0.28) * mote_m * shaft_m * 0.14;

		// Extra quiet negative-space center band so mist-emerge dossier copy pops cleanly
		float mid_quiet = smoothstep(0.55, 0.10, abs(ndc.y));
		col *= mix(1.0, 1.0 - clamp(center_dim * 0.55, 0.0, 0.65), mid_quiet);
	}

	// Soft flash envelope (restrained on modes 0, 4, 5)
	if (card_mode == 4) {
		col += mix(COL_CYAN, COL_RUST, 0.42) * clamp(flash_amount, 0.0, 1.0) * 0.14;
	} else if (card_mode == 0 || card_mode == 5) {
		col += mix(COL_CYAN, COL_PALE, 0.25) * clamp(flash_amount, 0.0, 1.0) * 0.10;
	} else {
		col += mix(acc, COL_PALE, 0.3) * clamp(flash_amount, 0.0, 1.0) * 0.28;
	}

	// Deep oxblood/abyss radial vignette for legibility under typography
	float vig = smoothstep(1.65, 0.28, length(ndc * vec2(0.76, 1.0)));
	if (card_mode == 0 || card_mode == 5) {
		vig = smoothstep(1.55, 0.22, length(ndc * vec2(0.72, 1.0)));
		col *= mix(0.14, 1.0, vig);
	} else {
		col *= mix(0.28, 1.0, vig);
	}

	// Mode 5 graceful fade into pure total darkness near progress = 0.85..1.0
	float coda_fade = 1.0;
	if (card_mode == 5) {
		coda_fade = 1.0 - smoothstep(0.66, 0.90, t);
		col *= coda_fade;
	}

	// Tone compression & ordered 4x4 Bayer quantization into Visual Bible 02 register
	col = col / (col + vec3(0.85));
	col = clamp(col, vec3(0.0), vec3(1.0));
	float b = bayer4x4(ivec2(q_px)) - 0.5;
	if (card_mode == 0 || card_mode == 4 || card_mode == 5) {
		// Finer dark-end tonal resolution prevents chunky gray speckles on 4K near-#040305 abyss
		const float HD_LEVELS = 24.0;
		float dither_amt = 0.58 * coda_fade;
		if (card_mode == 0) {
			float open_in = smoothstep(0.0, 0.07, t);
			dither_amt *= open_in;
			col = max(floor(col * HD_LEVELS + b * dither_amt + 0.5) / HD_LEVELS, vec3(0.0));
			col = mix(COL_ABYSS, col, 0.96 * open_in);
		} else {
			col = max(floor(col * HD_LEVELS + b * dither_amt + 0.5) / HD_LEVELS, vec3(0.0));
			col = mix(COL_ABYSS, col, 0.96 * coda_fade);
		}
	} else {
		const float LEVELS = 11.0;
		col = floor(col * LEVELS + b * 0.85 + 0.5) / LEVELS;
		col = mix(COL_ABYSS, col, 0.94);
	}

	COLOR = vec4(col, 1.0);
}
