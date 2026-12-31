// 7 bespoke grand-moment atmospheric cues for The Lost Husk (in-game cinematic takeovers).
// Pure physical-model synthesis via anidoodle music.mjs (zero downloads).
// Key center: D minor / Phrygian / Harmonic minor, 120 BPM (2.000 s/bar), rubato=0, ritard=1.

import {
  type Chord,
  type Note,
  type Part,
  type Piece,
  type Role,
  type Section,
} from "/home/dharmishthantal/.gemini/config/skills/anidoodle/engine/src/canvas-core/music/plan.ts";
import { midi } from "/home/dharmishthantal/.gemini/config/skills/anidoodle/engine/src/canvas-core/music/theory.ts";

const BPM = 120;
const BPB = 4;

type Tok = [string | string[], number, number?];

const put = (
  out: Note[],
  t: number,
  pitch: string | string[],
  d: number,
  v: number,
  role: Role,
  opts?: { roll?: number; kind?: string }
): void => {
  const list = Array.isArray(pitch) ? pitch : [pitch];
  for (const nm of list) {
    out.push({
      t,
      d,
      p: midi(nm),
      v: Math.max(0.03, Math.min(1.0, v)),
      role,
      ...(list.length > 1 && opts?.roll !== undefined ? { roll: opts.roll } : {}),
      ...(opts?.kind ? { kind: opts.kind } : {}),
    });
  }
};

const seq = (
  out: Note[],
  t0: number,
  role: Role,
  baseVel: number,
  tokens: Tok[],
  opts?: { roll?: number; kind?: string }
): void => {
  let t = t0;
  for (const [pitch, d, vm = 1] of tokens) {
    if (pitch !== "r") put(out, t, pitch, d, baseVel * vm, role, opts);
    t += d;
  }
};

const makePiece = (
  title: string,
  seed: number,
  mode: "phrygian" | "aeolian" | "harmonicMinor",
  harmony: Chord[],
  parts: Part[],
  bars = 2,
  tail = 1.8
): Piece => {
  const sections: Section[] = [
    {
      id: "moment",
      bars,
      mood: "tension",
      key: "D",
      mode,
      melody: ["stepwise", "drone"],
      dyn: [0.74, 0.74],
      ending: "tail",
    },
  ];
  return {
    title,
    seed,
    tail,
    harmony,
    parts: parts.filter((p) => p.notes.length > 0),
    arrangement: [{ id: "moment", kind: "intro", from: 0, bars }],
    plan: {
      style: "orchestral",
      tempo: BPM,
      meter: "4/4",
      swing: 0.5,
      rubato: 0,
      ritard: 1,
      pickupBeats: 0,
      sections,
    },
    fx: { clean: true },
  };
};

// 1. R1 Awakening (trimmed to 4.5s)
export const momentAwakening = (): Piece => {
  const sub: Note[] = [];
  const cello: Note[] = [];
  const pad: Note[] = [];
  const bow: Note[] = [];
  const celesta: Note[] = [];

  put(sub, 0.0, "D2", 7.8, 0.52, "bass");
  put(cello, 0.0, "D2", 7.8, 0.42, "bass");
  put(pad, 0.0, ["A3", "D4", "F4"], 4.0, 0.34, "accomp");
  put(pad, 4.0, ["G3", "Bb3", "Eb4"], 4.0, 0.38, "accomp");
  put(pad, 6.2, ["A3", "D4"], 2.0, 0.28, "accomp");

  seq(bow, 0.5, "melody", 0.62, [
    ["D4", 2.0, 0.90],
    ["Eb4", 1.5, 1.0],
    ["D4", 3.5, 0.78],
  ]);
  seq(celesta, 0.2, "color", 0.38, [
    ["A5", 0.7, 0.9], ["r", 1.0], ["F5", 0.6, 0.78], ["r", 1.2],
    ["Eb5", 0.8, 0.88], ["r", 0.8], ["D5", 1.4, 0.75],
  ]);

  return makePiece(
    "Moment - R1 Awakening",
    81001,
    "phrygian",
    [{ t: 0, name: "Dm" }, { t: 4, name: "Eb/D" }, { t: 8, name: "Dm" }],
    [
      { id: "sub", inst: "sub", role: "bass", notes: sub, gainDb: -6.0, send: 0.0, opts: { cut: 110 } },
      { id: "cello", inst: "strings", role: "bass", notes: cello, gainDb: -2.0, send: 0.10, opts: { attack: 0.22, release: 0.9, bass: true, bright: 0.48 } },
      { id: "pad", inst: "strings", role: "accomp", notes: pad, gainDb: -6.5, send: 0.20, opts: { attack: 0.55, release: 1.0, bright: 0.48, width: 0.50 } },
      { id: "bow", inst: "bowedSolo", role: "melody", notes: bow, gainDb: 5.5, pan: -0.04, send: 0.20, opts: { attack: 0.14, vibrato: 15, pressure: 0.58 } },
      { id: "celesta", inst: "celesta", role: "color", notes: celesta, gainDb: -4.0, send: 0.20 },
    ],
    3,
    2.0
  );
};

// 2. P5 / P16 / P25 Hollow Vistas (trimmed to 5.0s)
export const momentVistaHollow = (): Piece => {
  const sub: Note[] = [];
  const pad: Note[] = [];
  const choir: Note[] = [];
  const harp: Note[] = [];
  const bell: Note[] = [];

  put(sub, 0.0, "D2", 11.0, 0.44, "bass");
  put(pad, 0.0, ["D2", "A2", "F3", "D4"], 11.0, 0.40, "accomp");
  put(choir, 0.3, ["A3", "D4", "F4"], 10.4, 0.48, "color");
  put(bell, 0.0, "D5", 4.5, 0.42, "color");
  put(bell, 4.5, "A4", 4.5, 0.34, "color");
  put(bell, 8.2, "D5", 3.5, 0.26, "color");

  seq(harp, 0.4, "color", 0.42, [
    ["D4", 0.5, 0.95], ["A4", 0.5, 0.85], ["F5", 0.5, 0.80], ["E5", 0.5, 0.72],
    ["D5", 1.0, 0.76], ["r", 1.0],
    ["A4", 0.5, 0.80], ["D5", 0.5, 0.78], ["F5", 0.75, 0.72], ["D5", 1.5, 0.60],
    ["A4", 0.5, 0.65], ["D5", 0.75, 0.58], ["E5", 1.0, 0.50],
  ]);

  return makePiece(
    "Moment - Hollow Vista",
    81002,
    "aeolian",
    [{ t: 0, name: "Dm" }, { t: 4, name: "Dmadd9" }, { t: 8, name: "Dm" }],
    [
      { id: "sub", inst: "sub", role: "bass", notes: sub, gainDb: -6.5, send: 0.0, opts: { cut: 105 } },
      { id: "pad", inst: "strings", role: "accomp", notes: pad, gainDb: -5.0, send: 0.22, opts: { attack: 0.70, release: 1.2, bright: 0.50, width: 0.52 } },
      { id: "choir", inst: "choir", role: "color", notes: choir, gainDb: -6.5, send: 0.22, opts: { vowel: "ao", attack: 0.55, release: 1.2, width: 0.52 } },
      { id: "harp", inst: "harp", role: "color", notes: harp, gainDb: -2.0, send: 0.20 },
      { id: "bell", inst: "fmBell", role: "color", notes: bell, gainDb: -3.5, send: 0.22, opts: { ratio: 2.4, width: 0.40 } },
    ],
    3,
    2.2
  );
};

// 3. R16 Sluice Matriarch Reveal (trimmed to 4.8s)
export const momentBossMatriarch = (): Piece => {
  const sub: Note[] = [];
  const cello: Note[] = [];
  const brass: Note[] = [];
  const choir: Note[] = [];
  const timp: Note[] = [];
  const kick: Note[] = [];

  // Dark bass growl + rising timpani -> heavy D1/A1 drop at beat 3.5 (1.75s)
  put(cello, 0.0, "D2", 3.4, 0.42, "bass");
  seq(timp, 0.0, "drum", 0.36, [
    ["D2", 0.5, 0.55], ["D2", 0.5, 0.65], ["D2", 0.5, 0.78], ["D2", 0.5, 0.90],
    ["D2", 0.5, 1.0], ["A2", 0.5, 0.90], ["D2", 3.5, 0.95],
  ]);
  put(kick, 3.5, "C4", 1.2, 0.80, "drum");
  put(sub, 3.5, "D2", 8.5, 0.72, "bass");
  put(sub, 0.0, "D2", 3.4, 0.38, "bass");
  put(cello, 3.5, ["D2", "A2"], 8.5, 0.52, "bass");
  put(brass, 0.0, "D3", 3.4, 0.58, "melody");
  put(brass, 3.5, ["D3", "A3", "Eb4"], 4.4, 0.90, "melody");
  put(brass, 7.9, ["D3", "A3"], 4.0, 0.76, "melody");
  put(choir, 3.8, ["A3", "D4", "Eb4"], 7.6, 0.34, "color");

  return makePiece(
    "Moment - Sluice Matriarch",
    81003,
    "phrygian",
    [{ t: 0, name: "Dm" }, { t: 4, name: "Eb/D" }, { t: 8, name: "Dm" }],
    [
      { id: "sub", inst: "sub", role: "bass", notes: sub, gainDb: -4.5, send: 0.0, opts: { cut: 115 } },
      { id: "cello", inst: "strings", role: "bass", notes: cello, gainDb: -4.5, send: 0.12, opts: { attack: 0.14, release: 0.8, bass: true, bright: 0.42 } },
      { id: "brass", inst: "brass", role: "melody", notes: brass, gainDb: 6.5, send: 0.16, opts: { attack: 0.06, bright: 1.08, players: 4, width: 0.36 } },
      { id: "choir", inst: "choir", role: "color", notes: choir, gainDb: -12.5, send: 0.18, opts: { vowel: "ao", attack: 0.25, release: 1.0, width: 0.42 } },
      { id: "timp", inst: "timpani", role: "drum", notes: timp, gainDb: -7.5, send: 0.12, opts: { decay: 1.4 } },
      { id: "kick", inst: "kick", role: "drum", notes: kick, gainDb: -5.5, send: 0.08, opts: { soft: 0.85 } },
    ],
    4,
    2.5
  );
};

// 4. R15 Rat King Reveal (trimmed to 4.8s)
export const momentBossRatking = (): Piece => {
  const osti: Note[] = [];
  const cello: Note[] = [];
  const brass: Note[] = [];
  const pad: Note[] = [];
  const timp: Note[] = [];
  const sub: Note[] = [];

  // Scurrying 16th-note low spiccato accelerating into dissonant minor-second brass slam
  const pattern = ["D3", "Eb3", "D3", "F3", "D3", "Eb3", "A3", "G3"];
  for (let i = 0; i < 16; i++) {
    const nm = pattern[i % pattern.length];
    const vel = 0.56 + 0.026 * i;
    put(osti, i * 0.25, nm, 0.22, Math.min(0.96, vel), "accomp");
  }
  put(cello, 0.0, "D2", 10.6, 0.42, "bass");
  put(sub, 4.0, "D2", 6.8, 0.68, "bass");
  put(brass, 0.5, "D3", 3.3, 0.66, "melody");
  put(brass, 4.0, ["D3", "Eb3", "A3"], 6.6, 0.86, "melody");
  put(pad, 4.0, ["D4", "Eb4", "A4"], 6.2, 0.36, "accomp");
  put(timp, 4.0, "D2", 2.8, 0.58, "drum");
  put(timp, 6.0, "Eb2", 2.4, 0.46, "drum");

  return makePiece(
    "Moment - Rat King",
    81004,
    "phrygian",
    [{ t: 0, name: "Dm" }, { t: 4, name: "Eb/D" }, { t: 8, name: "Dm" }],
    [
      { id: "osti", inst: "strings", role: "accomp", notes: osti, gainDb: -6.5, send: 0.10, opts: { attack: 0.012, release: 0.08, bright: 0.62, width: 0.40 } },
      { id: "sub", inst: "sub", role: "bass", notes: sub, gainDb: -5.0, send: 0.0, opts: { cut: 115 } },
      { id: "cello", inst: "strings", role: "bass", notes: cello, gainDb: -4.5, send: 0.10, opts: { attack: 0.15, release: 0.7, bass: true, bright: 0.42 } },
      { id: "brass", inst: "brass", role: "melody", notes: brass, gainDb: 6.5, send: 0.16, opts: { attack: 0.05, bright: 1.10, players: 4, width: 0.36 } },
      { id: "pad", inst: "strings", role: "accomp", notes: pad, gainDb: -9.5, send: 0.16, opts: { attack: 0.08, release: 0.9, bright: 0.50, width: 0.44 } },
      { id: "timp", inst: "timpani", role: "drum", notes: timp, gainDb: -7.5, send: 0.12, opts: { decay: 1.5 } },
    ],
    3,
    2.2
  );
};

// 5. R12 Hollow Shoebill Reveal (trimmed to 5.5s)
export const momentBossShoebill = (): Piece => {
  const celesta: Note[] = [];
  const bow: Note[] = [];
  const sub: Note[] = [];
  const brass: Note[] = [];
  const choir: Note[] = [];
  const bell: Note[] = [];
  const timp: Note[] = [];
  const kick: Note[] = [];

  // Tense quiet high opening -> brief vacuum breath (beat 2.6..3.5) -> towering brass/choir/bell drop
  put(celesta, 0.0, "A6", 1.2, 0.36, "color");
  put(celesta, 1.3, "Eb6", 1.1, 0.34, "color");
  put(bow, 0.0, "D5", 2.5, 0.34, "melody");

  // Drop at beat 3.5 (1.75s)
  put(kick, 3.5, "C4", 1.2, 0.80, "drum");
  put(timp, 3.5, "D2", 3.2, 0.82, "drum");
  put(sub, 3.5, "D2", 11.0, 0.72, "bass");
  put(brass, 3.5, ["D3", "A3", "D4", "F4"], 4.8, 0.90, "melody");
  put(brass, 8.3, ["D3", "A3", "F4"], 5.2, 0.78, "melody");
  put(choir, 3.8, ["A3", "D4", "F4"], 9.5, 0.36, "color");
  put(bell, 3.5, ["D5", "A5"], 5.0, 0.50, "color");
  put(bell, 8.5, "D5", 4.5, 0.38, "color");
  put(bow, 4.2, "A4", 4.2, 0.52, "melody");
  put(bow, 8.4, "D4", 4.5, 0.48, "melody");

  return makePiece(
    "Moment - Hollow Shoebill",
    81005,
    "harmonicMinor",
    [{ t: 0, name: "Dm" }, { t: 3.5, name: "Dm" }, { t: 8, name: "Dm" }],
    [
      { id: "celesta", inst: "celesta", role: "color", notes: celesta, gainDb: -5.0, send: 0.22 },
      { id: "bow", inst: "bowedSolo", role: "melody", notes: bow, gainDb: 4.0, send: 0.18, opts: { attack: 0.16, vibrato: 12, pressure: 0.52 } },
      { id: "sub", inst: "sub", role: "bass", notes: sub, gainDb: -5.0, send: 0.0, opts: { cut: 115 } },
      { id: "brass", inst: "brass", role: "melody", notes: brass, gainDb: 6.5, send: 0.16, opts: { attack: 0.045, bright: 1.12, players: 4, width: 0.38 } },
      { id: "choir", inst: "choir", role: "color", notes: choir, gainDb: -12.0, send: 0.18, opts: { vowel: "ao", attack: 0.22, release: 1.1, width: 0.44 } },
      { id: "bell", inst: "fmBell", role: "color", notes: bell, gainDb: -5.5, send: 0.20, opts: { ratio: 2.4, width: 0.38 } },
      { id: "timp", inst: "timpani", role: "drum", notes: timp, gainDb: -7.5, send: 0.12, opts: { decay: 1.6 } },
      { id: "kick", inst: "kick", role: "drum", notes: kick, gainDb: -5.5, send: 0.08, opts: { soft: 0.85 } },
    ],
    4,
    2.5
  );
};

// 6. R12 Wing-Sever Phase 2 Transition (trimmed to 4.0s)
export const momentWingSever = (): Piece => {
  const kick: Note[] = [];
  const timp: Note[] = [];
  const snare: Note[] = [];
  const sub: Note[] = [];
  const brass: Note[] = [];
  const pad: Note[] = [];
  const bell: Note[] = [];
  const cello: Note[] = [];

  // Immediate sever slam + D Phrygian minor-second clash + iron bell -> low pulsing cello aftermath
  put(kick, 0.0, "C4", 1.2, 0.92, "drum");
  put(timp, 0.0, "D2", 2.4, 0.88, "drum");
  put(snare, 0.0, "D4", 0.5, 0.68, "drum");
  put(sub, 0.0, "D2", 9.0, 0.72, "bass");
  put(brass, 0.0, ["D3", "Eb3", "A3", "D4"], 4.8, 0.92, "melody");
  put(pad, 0.0, ["D4", "Eb4", "G4"], 4.2, 0.36, "accomp");
  put(bell, 0.0, ["D5", "Eb5"], 4.5, 0.52, "color");

  // Grounded cello pulse aftermath
  seq(cello, 2.2, "bass", 0.52, [
    ["D2", 0.8, 1.0], ["r", 0.2], ["D2", 0.8, 0.85], ["r", 0.2],
    ["Eb2", 0.8, 0.90], ["r", 0.2], ["D2", 3.4, 0.72],
  ]);

  return makePiece(
    "Moment - Wing Sever",
    81006,
    "phrygian",
    [{ t: 0, name: "Eb/D" }, { t: 4, name: "Dm" }],
    [
      { id: "kick", inst: "kick", role: "drum", notes: kick, gainDb: -5.0, send: 0.08, opts: { soft: 0.8 } },
      { id: "timp", inst: "timpani", role: "drum", notes: timp, gainDb: -6.8, send: 0.12, opts: { decay: 1.5 } },
      { id: "snare", inst: "snare", role: "drum", notes: snare, gainDb: -8.0, send: 0.12 },
      { id: "sub", inst: "sub", role: "bass", notes: sub, gainDb: -4.5, send: 0.0, opts: { cut: 115 } },
      { id: "brass", inst: "brass", role: "melody", notes: brass, gainDb: 6.5, send: 0.16, opts: { attack: 0.03, bright: 1.15, players: 4, width: 0.36 } },
      { id: "pad", inst: "strings", role: "accomp", notes: pad, gainDb: -9.5, send: 0.16, opts: { attack: 0.03, release: 0.9, bright: 0.56, width: 0.42 } },
      { id: "bell", inst: "fmBell", role: "color", notes: bell, gainDb: -5.5, send: 0.18, opts: { ratio: 2.75, width: 0.36 } },
      { id: "cello", inst: "strings", role: "bass", notes: cello, gainDb: -4.0, send: 0.10, opts: { attack: 0.06, release: 0.35, bass: true, bright: 0.44 } },
    ],
    3,
    2.2
  );
};

// 7. P13 Funeral / R17 Truth Requiem (trimmed to 5.0s)
export const momentFuneralRequiem = (): Piece => {
  const piano: Note[] = [];
  const bow: Note[] = [];
  const choir: Note[] = [];
  const sub: Note[] = [];

  put(sub, 0.0, "D2", 10.6, 0.30, "bass");
  put(piano, 0.0, ["D3", "A3", "F3"], 4.0, 0.44, "accomp", { roll: 0.04 });
  put(piano, 4.0, ["Bb2", "F3", "D3"], 4.0, 0.36, "accomp", { roll: 0.04 });
  put(piano, 8.0, ["A2", "E3", "C#3"], 3.0, 0.28, "accomp", { roll: 0.04 });

  seq(bow, 0.4, "melody", 0.72, [
    ["D4", 1.8, 0.92],
    ["F4", 2.0, 1.0],
    ["E4", 2.0, 0.88],
    ["D4", 3.4, 0.76],
  ]);
  put(choir, 1.2, ["A3", "D4", "F4"], 9.0, 0.28, "color");

  return makePiece(
    "Moment - Funeral Requiem",
    81007,
    "harmonicMinor",
    [{ t: 0, name: "Dm" }, { t: 4, name: "Bbmaj7" }, { t: 8, name: "A" }],
    [
      { id: "sub", inst: "sub", role: "bass", notes: sub, gainDb: -8.0, send: 0.0, opts: { cut: 95 } },
      { id: "piano", inst: "piano", role: "accomp", notes: piano, gainDb: -6.5, send: 0.20 },
      { id: "bow", inst: "bowedSolo", role: "melody", notes: bow, gainDb: 7.5, pan: -0.04, send: 0.20, opts: { attack: 0.14, vibrato: 16, pressure: 0.58 } },
      { id: "choir", inst: "choir", role: "color", notes: choir, gainDb: -13.5, send: 0.20, opts: { vowel: "ao", attack: 0.8, release: 1.4, width: 0.44 } },
    ],
    3,
    2.2
  );
};
