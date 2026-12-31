// Original 104.00-second score for the official 4K60 trailer of The Lost Husk.
// Pure physical-model synthesis via anidoodle's music.mjs engine (zero downloads).
//
// Locked Timeline: 120 BPM, 4/4, 2.000 s/bar, 52 bars = 104.00 seconds exact.
// Key/Mode center: D minor (Phrygian cold open -> Aeolian stalk/map/coda -> Harmonic Minor boss climax).
// Signature original motif ("Sunken Husk Cell"): asymmetric Phrygian sigh + tritone shadow.
//   rubato: 0, ritard: 1, constant plan section dyn so perform.ts inserts zero caesura stretches
//   and every written bar b lands at EXACTLY b * 2.000 seconds.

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
const BPB = 4; // 4/4 -> 2.000 s/bar
const TOTAL_BARS = 52; // 52 * 2.000 s = 104.000 s

const barToBeat = (bar: number): number => bar * BPB;

type Tok = [string | string[], number, number?]; // [note(s), durationInBeats, velScale]

/** Push sequential note tokens starting at beat `t0`. Use "r" for rest. */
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
    if (pitch !== "r") {
      const list = Array.isArray(pitch) ? pitch : [pitch];
      for (const nm of list) {
        out.push({
          t,
          d,
          p: midi(nm),
          v: Math.max(0.03, Math.min(1.0, baseVel * vm)),
          role,
          ...(list.length > 1 && opts?.roll !== undefined ? { roll: opts.roll } : {}),
          ...(opts?.kind ? { kind: opts.kind } : {}),
        });
      }
    }
    t += d;
  }
};

/** Push a single note or chord directly at beat `t`. */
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

/** Helper to repeat an 8th-note or 16th-note ostinato pattern across one bar. */
const ostiBar = (
  out: Note[],
  bar: number,
  pattern: string[],
  stepBeats: number,
  vels: number[],
  role: Role
): void => {
  const t0 = barToBeat(bar);
  for (let i = 0; i < pattern.length; i++) {
    const nm = pattern[i];
    if (nm === "r") continue;
    put(out, t0 + i * stepBeats, nm, stepBeats * 0.85, vels[i % vels.length], role);
  }
};

export const trailerScore = (): Piece => {
  // Part note buckets
  const leadBow: Note[] = [];     // solo violin/viola melody (cold open, R1, funeral walk)
  const leadBrass: Note[] = [];   // heroic-dread horns/trumpets (bosses & wing-sever peak)
  const stringsPad: Note[] = [];  // wide dark string ensemble chords (carefully low-interval clean)
  const ostiStrings: Note[] = []; // crisp spiccato low/mid string engine
  const celloBass: Note[] = [];   // low string basses (octaves / roots, no close thirds low)
  const subNotes: Note[] = [];    // deep sine sub pedal (D1/D2, Eb1, Bb1, Ab1, G1, A1)
  const choirNotes: Note[] = [];  // formant choir swells ("u" mysterious, "a" epic climax)
  const pianoNotes: Note[] = [];  // stark subterranean piano (funeral walk, title slam, coda)
  const harpNotes: Note[] = [];   // cold cavern drips & map/lake sweeps
  const celestaNotes: Note[] = [];// eerie upper harmonic sighs (sweet range C5-G7)
  const bellNotes: Note[] = [];   // dark metallic FM cathedral toll (cold open, slams, title)
  const kickNotes: Note[] = [];   // concert bass drum (orch kit)
  const snareNotes: Note[] = [];  // concert snare / tension rolls
  const timpNotes: Note[] = [];   // tuned concert timpani (C2=36..A3=57, sweet D2..A3)
  const hatNotes: Note[] = [];    // quiet tension pulse / clash cymbals (kind: "crash")

  const harmony: Chord[] = [];
  const ch = (bar: number, name: string, beatOff = 0): void => {
    harmony.push({ t: barToBeat(bar) + beatOff, name });
  };

  // =========================================================================
  // 1. BARS 0-2 (0.00-4.00s): Cold Open — cyan filament reveal
  //    D phrygian sigh, sub drone + distant cathedral bell + fragile drips
  // =========================================================================
  ch(0, "Dm");
  ch(1, "Eb/D");

  // Opens audibly haunting (~7-10 LU under body), never silent dead air
  put(subNotes, barToBeat(0), "D2", 7.8, 0.50, "bass");
  put(celloBass, barToBeat(0), "D2", 7.8, 0.38, "bass");
  put(stringsPad, barToBeat(0), ["A3", "D4", "F4"], 4.0, 0.30, "accomp");
  put(stringsPad, barToBeat(1), ["G3", "Bb3", "Eb4"], 3.9, 0.32, "accomp");

  // Distant muffled bell tolls once on frame 0 and echoes Phrygian b2 on bar 1
  put(bellNotes, barToBeat(0) + 0.0, "D5", 3.5, 0.44, "color");
  put(bellNotes, barToBeat(1) + 2.0, "Eb5", 2.0, 0.32, "color");

  // Sparse cold celesta/harp droplets keep organic motion (prevents formless wash)
  seq(celestaNotes, barToBeat(0), "color", 0.36, [
    ["r", 0.5], ["A5", 0.5, 0.92], ["r", 1.0], ["F5", 0.5, 0.80], ["r", 1.5],
    ["Eb5", 1.0, 0.88], ["D5", 1.0, 0.78], ["r", 0.5], ["A5", 0.5, 0.80], ["r", 1.0],
  ]);
  seq(harpNotes, barToBeat(0), "color", 0.38, [
    ["D4", 0.5, 0.9], ["r", 1.0], ["A4", 0.5, 0.7], ["D5", 0.5, 0.65], ["r", 1.5],
    ["D4", 0.5, 0.8], ["r", 1.0], ["Bb4", 0.5, 0.75], ["Eb5", 0.5, 0.7], ["r", 1.5],
  ]);

  // =========================================================================
  // 2. BARS 2-5 (4.00-10.00s): R1 Wake — weeping civic fresco
  //    Subterranean Motif A stated softly by solo bowed violin
  // =========================================================================
  ch(2, "Dm");
  ch(3, "Eb");
  ch(4, "Dm");

  put(subNotes, barToBeat(2), "D2", 4.0, 0.34, "bass");
  put(subNotes, barToBeat(3), "Eb2", 4.0, 0.34, "bass");
  put(subNotes, barToBeat(4), "D2", 4.0, 0.36, "bass");

  put(celloBass, barToBeat(2), "D2", 3.9, 0.28, "bass");
  put(celloBass, barToBeat(3), "Eb2", 3.9, 0.28, "bass");
  put(celloBass, barToBeat(4), "D2", 3.9, 0.30, "bass");

  // Dark open chords in mid register (contrary/oblique motion, zero parallel 5ths, below melody)
  put(stringsPad, barToBeat(2), ["F3", "A3", "D4"], 3.9, 0.24, "accomp");
  put(stringsPad, barToBeat(3), ["G3", "Bb3", "Eb4"], 3.9, 0.25, "accomp");
  put(stringsPad, barToBeat(4), ["F3", "A3", "D4"], 3.9, 0.24, "accomp");

  // Motif A ("Sunken Husk Cell") — bowedSolo lead in clear presence register
  // Bar 2: sigh up Phrygian half-step, step to F5, haunting fall to Bb4
  // Bar 3: step to A4, eerie leap to Eb5, sigh back to D5
  // Bar 4: echo fragmented lower cell D5-C5-Bb4-A4
  seq(leadBow, barToBeat(2), "melody", 0.56, [
    ["r", 0.5], ["D5", 1.0, 0.92], ["Eb5", 0.5, 1.0], ["F5", 1.5, 1.05], ["C5", 0.5, 0.85],
    ["Bb4", 1.5, 0.88], ["A4", 0.5, 0.9], ["Eb5", 1.0, 1.02], ["D5", 1.0, 0.9],
    ["r", 0.5], ["C5", 0.5, 0.82], ["Bb4", 1.0, 0.88], ["A4", 1.5, 0.84], ["r", 0.5],
  ]);

  // Quiet weeping harp pulse under R1 wake
  for (let b = 2; b < 5; b++) {
    const ptn = b === 3
      ? ["Eb4", "r", "Bb4", "r", "G4", "r", "Eb4", "r"]
      : ["D4", "r", "A4", "r", "F4", "r", "D4", "r"];
    ostiBar(harpNotes, b, ptn, 0.5, [0.24, 0.16, 0.20, 0.16], "color");
  }

  // =========================================================================
  // 3. BARS 5-8 (10.00-16.00s): R_SCI — specimen jars & heartbeat enters
  //    D phrygian -> C -> Bb -> A7 cadence into P2 stalk
  // =========================================================================
  ch(5, "Dm");
  ch(6, "Bb");
  ch(7, "A7");

  put(subNotes, barToBeat(5), "D2", 3.9, 0.40, "bass");
  put(subNotes, barToBeat(6), "Bb1", 3.9, 0.42, "bass");
  put(subNotes, barToBeat(7), "A1", 3.9, 0.44, "bass");

  put(celloBass, barToBeat(5), "D2", 3.9, 0.34, "bass");
  put(celloBass, barToBeat(6), "Bb2", 3.9, 0.34, "bass");
  put(celloBass, barToBeat(7), "A2", 3.9, 0.36, "bass");

  put(stringsPad, barToBeat(5), ["D3", "A3", "F4"], 3.9, 0.28, "accomp");
  put(stringsPad, barToBeat(6), ["D3", "F3", "Bb3"], 3.9, 0.30, "accomp");
  put(stringsPad, barToBeat(7), ["E3", "G3", "C#4"], 3.9, 0.32, "accomp");

  // Varied Motif A answer — rises to G5 question on A7 dominant
  seq(leadBow, barToBeat(5), "melody", 0.60, [
    ["r", 0.5], ["D5", 0.5, 0.9], ["Eb5", 0.5, 0.98], ["F5", 1.0, 1.04], ["D5", 1.0, 0.92], ["r", 0.5],
    ["D5", 1.0, 0.95], ["F5", 0.5, 1.02], ["G5", 1.5, 1.08], ["F5", 0.5, 0.92], ["r", 0.5],
    ["E5", 1.5, 1.0], ["D5", 0.5, 0.92], ["C#5", 1.5, 0.94], ["r", 0.5],
  ]);

  // Delicate celesta echo in specimen jar high glass register (sparse, between phrase notes)
  seq(celestaNotes, barToBeat(5), "color", 0.22, [
    ["r", 3.0], ["A5", 0.5], ["F5", 0.5],
    ["r", 3.0], ["Bb5", 0.5], ["G5", 0.5],
    ["r", 3.0], ["E6", 0.5], ["C#6", 0.5],
  ]);

  // Soft heartbeat kick enters bar 5 (lub-dub: beat 1 + beat 1.75)
  for (let b = 5; b < 8; b++) {
    const t0 = barToBeat(b);
    const v = 0.28 + (b - 5) * 0.04;
    put(kickNotes, t0 + 0.0, "C4", 0.5, v, "drum");
    put(kickNotes, t0 + 0.75, "C4", 0.4, v * 0.65, "drum");
    put(kickNotes, t0 + 2.0, "C4", 0.5, v * 0.85, "drum");
    if (b === 7) put(kickNotes, t0 + 3.0, "C4", 0.5, v * 0.95, "drum");
    // Faint clock-like rim pulse
    put(snareNotes, t0 + 3.0, "C4", 0.25, 0.14 + (b - 5) * 0.03, "drum", { kind: "cross" });
  }

  // Subtle harp under-motion
  for (let b = 5; b < 8; b++) {
    const ptn = b === 5
      ? ["D4", "A4", "F4", "A4", "D4", "Eb4", "F4", "A4"]
      : b === 6
      ? ["Bb3", "F4", "D4", "F4", "Bb3", "D4", "G4", "F4"]
      : ["A3", "E4", "C#4", "E4", "A3", "E4", "G4", "E4"];
    ostiBar(harpNotes, b, ptn, 0.5, [0.22, 0.15, 0.18, 0.14], "color");
  }

  // =========================================================================
  // 4. BARS 8-10 (16.00-20.00s): P2 Dark Stalk — prowling subterranean ostinato
  // =========================================================================
  ch(8, "Dm");
  ch(9, "Gm");

  ostiBar(ostiStrings, 8, ["D3", "D3", "A3", "D3", "Bb3", "A3", "F3", "A3"], 0.5, [0.46, 0.30, 0.36, 0.28, 0.42, 0.32, 0.34, 0.30], "accomp");
  ostiBar(ostiStrings, 9, ["G3", "G3", "D4", "G3", "Bb3", "G3", "F3", "E3"], 0.5, [0.48, 0.32, 0.38, 0.30, 0.44, 0.34, 0.36, 0.32], "accomp");

  put(subNotes, barToBeat(8), "D2", 3.9, 0.46, "bass");
  put(subNotes, barToBeat(9), "G1", 3.9, 0.48, "bass");
  put(celloBass, barToBeat(8), "D2", 1.8, 0.44, "bass");
  put(celloBass, barToBeat(8) + 2, "D2", 1.8, 0.40, "bass");
  put(celloBass, barToBeat(9), "G2", 1.8, 0.46, "bass");
  put(celloBass, barToBeat(9) + 2, "G2", 1.8, 0.42, "bass");

  put(stringsPad, barToBeat(8), ["F3", "A3", "D4"], 3.9, 0.26, "accomp");
  put(stringsPad, barToBeat(9), ["G3", "Bb3", "D4"], 3.9, 0.28, "accomp");

  // Dark stalk kick & rim pulse
  for (let b = 8; b < 10; b++) {
    const t0 = barToBeat(b);
    put(kickNotes, t0 + 0.0, "C4", 0.5, 0.44, "drum");
    put(kickNotes, t0 + 1.5, "C4", 0.4, 0.34, "drum");
    put(kickNotes, t0 + 3.0, "C4", 0.5, 0.40, "drum");
    put(snareNotes, t0 + 2.0, "C4", 0.25, 0.22, "drum", { kind: "cross" });
    put(hatNotes, t0 + 0.5, "C4", 0.2, 0.16, "drum");
    put(hatNotes, t0 + 1.5, "C4", 0.2, 0.16, "drum");
    put(hatNotes, t0 + 2.5, "C4", 0.2, 0.18, "drum");
    put(hatNotes, t0 + 3.5, "C4", 0.2, 0.20, "drum");
  }

  // Bowed motif fragment creeps forward
  seq(leadBow, barToBeat(8), "melody", 0.58, [
    ["D5", 1.5, 0.96], ["F5", 0.5, 0.94], ["E5", 1.0, 0.9], ["D5", 1.0, 0.88],
    ["Bb4", 1.0, 0.92], ["D5", 0.5, 0.96], ["Eb5", 0.5, 1.0], ["D5", 1.5, 0.92], ["r", 0.5],
  ]);

  // =========================================================================
  // 5. BARS 10-13 (20.00-26.00s): 30-Room World Map Reveal (reveals at beat 46 = 23.0s)
  //    Rising tension build, wide harp sweep, distant choir halo
  // =========================================================================
  ch(10, "Bb");
  ch(11, "F");
  ch(12, "A7");

  ostiBar(ostiStrings, 10, ["Bb3", "Bb3", "F3", "Bb3", "D4", "Bb3", "F3", "Bb3"], 0.5, [0.46, 0.34, 0.40, 0.34, 0.48, 0.36, 0.40, 0.38], "accomp");
  ostiBar(ostiStrings, 11, ["F3", "F3", "C4", "F3", "A3", "F3", "C4", "F3"], 0.5, [0.50, 0.38, 0.44, 0.38, 0.52, 0.42, 0.46, 0.44], "accomp");
  ostiBar(ostiStrings, 12, ["E3", "E3", "A3", "E3", "C#4", "A3", "E4", "C#4"], 0.5, [0.54, 0.44, 0.50, 0.46, 0.58, 0.52, 0.62, 0.58], "accomp");

  put(subNotes, barToBeat(10), "Bb1", 3.9, 0.48, "bass");
  put(subNotes, barToBeat(11), "F2", 3.9, 0.52, "bass");
  put(subNotes, barToBeat(12), "A1", 3.9, 0.56, "bass");

  put(celloBass, barToBeat(10), "Bb2", 3.9, 0.44, "bass");
  put(celloBass, barToBeat(11), "F2", 3.9, 0.48, "bass");
  put(celloBass, barToBeat(12), "A2", 3.9, 0.54, "bass");

  put(stringsPad, barToBeat(10), ["Bb3", "D4", "F4"], 3.9, 0.32, "accomp");
  put(stringsPad, barToBeat(11), ["A3", "C4", "F4"], 3.9, 0.38, "accomp");
  put(stringsPad, barToBeat(12), ["A3", "C#4", "E4", "G4"], 3.9, 0.44, "accomp");

  // Map reveal (bar 11 beat 2 = 23.00s): mysterious distant choir "u" + wide ascending harp sweep
  put(choirNotes, barToBeat(11) + 2.0, ["A3", "C4", "F4"], 2.0, 0.32, "color");
  put(choirNotes, barToBeat(12), ["A3", "E4", "G4"], 3.8, 0.40, "color");
  put(bellNotes, barToBeat(11) + 2.0, "F5", 2.5, 0.28, "color");

  seq(harpNotes, barToBeat(11) + 2.0, "color", 0.38, [
    ["F4", 0.25], ["A4", 0.25], ["C5", 0.25], ["F5", 0.25], ["A5", 0.5], ["C6", 0.5],
    ["E4", 0.25], ["A4", 0.25], ["C#5", 0.25], ["E5", 0.25], ["G5", 0.5], ["A5", 0.5], ["E5", 0.5], ["C#5", 0.5], ["A4", 1.0],
  ]);

  // Rising bowed lead into bar 13 hook drop
  seq(leadBow, barToBeat(10), "melody", 0.66, [
    ["D5", 1.5, 0.94], ["F5", 0.5, 0.96], ["G5", 1.0, 1.0], ["F5", 1.0, 0.95],
    ["C5", 1.0, 0.94], ["E5", 1.0, 1.0], ["G5", 1.5, 1.05], ["F5", 0.5, 0.98],
    ["E5", 1.0, 1.02], ["F5", 0.5, 1.04], ["G5", 0.5, 1.08], ["F5", 1.0, 1.04], ["E5", 0.5, 0.98], ["D5", 0.5, 0.96],
  ]);

  // Tension build drums (bar 11 -> 12 snare build + timpani roll on beat 3-4 of bar 12)
  put(kickNotes, barToBeat(10), "C4", 0.5, 0.46, "drum");
  put(kickNotes, barToBeat(10) + 2, "C4", 0.5, 0.42, "drum");
  put(kickNotes, barToBeat(11), "C4", 0.5, 0.50, "drum");
  put(kickNotes, barToBeat(11) + 2, "C4", 0.5, 0.54, "drum");
  for (let b = 0; b < 4; b++) {
    put(kickNotes, barToBeat(12) + b, "C4", 0.5, 0.52 + b * 0.06, "drum");
  }
  for (let i = 0; i < 8; i++) {
    put(snareNotes, barToBeat(11) + i * 0.5, "C4", 0.25, 0.16 + i * 0.03, "drum");
  }
  for (let i = 0; i < 16; i++) {
    put(snareNotes, barToBeat(12) + i * 0.25, "C4", 0.18, 0.22 + i * 0.032, "drum");
  }
  put(timpNotes, barToBeat(12) + 2.0, "A2", 1.9, 0.58, "drum", { kind: "roll" });

  // =========================================================================
  // 6. BARS 13-20 (26.00-40.00s): P10 Static Pulse/Rat + P5 Bat + P11 Prison
  //    Urgent 3-3-2 kick+timpani ostinato + driving spiccato + Motif B hook
  // =========================================================================
  const hookChords = ["Dm", "Bb", "Gm", "A7", "Dm", "Eb", "A7"];
  const hookRoots = ["D", "Bb", "G", "A", "D", "Eb", "A"];
  const hookPads: string[][] = [
    ["F3", "A3", "D4"],
    ["F3", "Bb3", "D4"],
    ["G3", "Bb3", "D4"],
    ["E3", "G3", "C#4"],
    ["F3", "A3", "D4"],
    ["G3", "Bb3", "Eb4"],
    ["E3", "G3", "C#4"],
  ];
  const hookOsti: string[][] = [
    ["D3", "D3", "A3", "D3", "F3", "D3", "A3", "F3"],
    ["Bb3", "D3", "F3", "Bb3", "D3", "F3", "Bb3", "F3"],
    ["G3", "D3", "Bb3", "G3", "D3", "Bb3", "G3", "D3"],
    ["A3", "E3", "C#3", "A3", "E3", "C#3", "A3", "E3"],
    ["D3", "D3", "A3", "D3", "F3", "D3", "A3", "F3"],
    ["Eb3", "Eb3", "Bb3", "Eb3", "G3", "Eb3", "Bb3", "G3"],
    ["A3", "E3", "G3", "E3", "C#3", "E3", "A3", "E3"],
  ];

  // Clash cymbal on hook arrival (bar 13) & Bat ascent (bar 16)
  put(hatNotes, barToBeat(13), "C4", 1.5, 0.52, "drum", { kind: "crash" });
  put(hatNotes, barToBeat(16), "C4", 1.2, 0.40, "drum", { kind: "crash" });

  for (let k = 0; k < 7; k++) {
    const b = 13 + k;
    const t0 = barToBeat(b);
    ch(b, hookChords[k]);
    const r = hookRoots[k];
    const subOct = r === "Bb" || r === "A" || r === "G" ? `${r}1` : `${r}2`;
    const celOct = `${r}2`;
    const timpNote = r === "Eb" ? "Eb2" : r === "A" ? "A2" : r === "G" ? "G2" : r === "Bb" ? "Bb2" : "D2";

    put(subNotes, t0, subOct, 3.85, 0.56, "bass");
    put(celloBass, t0, celOct, 1.4, 0.52, "bass");
    put(celloBass, t0 + 1.5, celOct, 1.4, 0.46, "bass");
    put(celloBass, t0 + 3.0, celOct, 0.9, 0.50, "bass");

    put(stringsPad, t0, hookPads[k], 3.9, 0.34, "accomp");
    ostiBar(ostiStrings, b, hookOsti[k], 0.5, [0.58, 0.40, 0.48, 0.38, 0.54, 0.40, 0.48, 0.42], "accomp");

    // 3-3-2 driving tension kick + timpani ostinato
    const hits332 = [0, 0.75, 1.5, 2.0, 2.75, 3.5];
    for (let hi = 0; hi < hits332.length; hi++) {
      const h = hits332[hi];
      const acc = h === 0 ? 0.68 : h === 2.0 ? 0.60 : 0.48;
      put(kickNotes, t0 + h, "C4", 0.35, acc, "drum");
      if (h === 0 || h === 1.5 || h === 3.0) {
        put(timpNotes, t0 + h, timpNote, 0.5, acc * 0.78, "drum");
      }
    }
    put(timpNotes, t0 + 3.0, timpNote, 0.45, 0.44, "drum");
    put(snareNotes, t0 + 3.0, "C4", 0.3, 0.50, "drum");
    if (k === 6) {
      // Bar 19 transition fill into Four Biomes
      for (let i = 0; i < 8; i++) put(snareNotes, t0 + 2.0 + i * 0.25, "C4", 0.16, 0.30 + i * 0.04, "drum");
    }
    // Crisp quiet tension hats (8ths first, escalating to 16ths in P11 bars 18-19)
    const hatSteps = k >= 5 ? 16 : 8;
    const hatStepD = k >= 5 ? 0.25 : 0.5;
    for (let s = 0; s < hatSteps; s++) {
      put(hatNotes, t0 + s * hatStepD, "C4", 0.14, s % (hatSteps / 4) === 0 ? 0.22 : 0.11, "drum");
    }
  }

  // Hook brass punches on Static Pulse (bar 13 beat 2 = 27.0s) & Prison gate (bar 18 = 36.0s)
  // Kept restrained so they punctuate beneath the bowed hook without out-shouting Bar 35!
  put(leadBrass, barToBeat(13), ["D4", "A4"], 1.2, 0.32, "color");
  put(leadBrass, barToBeat(16), ["G3", "D4"], 1.2, 0.28, "color");
  put(leadBrass, barToBeat(18), ["Eb4", "Bb4"], 1.2, 0.34, "color");

  // Motif B driving bowed/violin hook (reuses & develops Motif A rhythm/contour)
  seq(leadBow, barToBeat(13), "melody", 0.72, [
    // Bar 13 (Dm) — urgent call
    ["D5", 0.75, 1.0], ["F5", 0.75, 1.04], ["E5", 0.5, 0.96], ["D5", 1.0, 0.94], ["A4", 1.0, 0.90],
    // Bar 14 (Bb) — step arch
    ["Bb4", 0.75, 0.96], ["D5", 0.75, 1.02], ["F5", 0.5, 1.08], ["Eb5", 1.0, 0.98], ["D5", 1.0, 0.94],
    // Bar 15 (Gm) — climbs to G5
    ["G5", 0.75, 1.08], ["F5", 0.75, 1.02], ["D5", 0.5, 0.96], ["Bb4", 1.0, 0.92], ["D5", 1.0, 0.96],
    // Bar 16 (A7) — turn back through C#5
    ["E5", 1.0, 1.0], ["F5", 0.5, 1.02], ["E5", 0.5, 0.98], ["C#5", 1.5, 0.96], ["r", 0.5],
    // Bar 17 (Dm) — Bat ascent varied sequence upward
    ["E5", 0.75, 1.02], ["F5", 0.75, 1.06], ["G5", 0.5, 1.10], ["F5", 1.0, 1.0], ["D5", 1.0, 0.94],
    // Bar 18 (Eb) — Phrygian menace sigh
    ["Eb5", 0.75, 1.06], ["G5", 0.75, 1.08], ["F5", 0.5, 1.02], ["Eb5", 1.0, 0.98], ["D5", 1.0, 0.96],
    // Bar 19 (A7) — pushes into Four Biomes
    ["C#5", 1.0, 0.98], ["E5", 0.5, 1.02], ["F5", 0.5, 1.04], ["E5", 1.0, 1.02], ["G5", 1.0, 1.08],
  ]);

  // =========================================================================
  // 7. BARS 20-25 (40.00-50.00s): Four Biomes — harmonic widening crescendo
  //    Bar 20: Black Lake (Bb) | Bar 21: Rot Forest (Eb) | Bar 22: Black-Ice (Ab tritone!)
  //    Bars 23-24: Blood-Moon Parapet (G -> A7 huge build to Boss I)
  // =========================================================================
  ch(20, "Bb");
  ch(21, "Eb");
  ch(22, "Ab");
  ch(23, "Gm");
  ch(24, "A7");

  const biomeSpecs: Array<{
    bar: number;
    sub: string;
    cello: string;
    pad: string[];
    osti: string[];
    choir: string[];
    timp: string;
    e: number;
  }> = [
    { bar: 20, sub: "Bb1", cello: "Bb2", pad: ["Bb3", "D4", "F4"], osti: ["Bb3", "F3", "D4", "F3", "Bb3", "F3", "D4", "F3"], choir: ["D4", "F4", "Bb4"], timp: "Bb2", e: 0.62 },
    { bar: 21, sub: "Eb2", cello: "Eb2", pad: ["Eb3", "G3", "Bb3"], osti: ["Eb3", "Bb3", "G3", "Bb3", "Eb3", "Bb3", "G3", "Bb3"], choir: ["Eb4", "G4", "Bb4"], timp: "Eb2", e: 0.66 },
    { bar: 22, sub: "Ab1", cello: "Ab2", pad: ["Ab3", "C4", "Eb4"], osti: ["Ab3", "Eb3", "C4", "Eb3", "Ab3", "Eb3", "C4", "Eb3"], choir: ["Eb4", "Ab4", "C5"], timp: "Ab2", e: 0.72 },
    { bar: 23, sub: "G1", cello: "G2", pad: ["G3", "Bb3", "D4"], osti: ["G3", "D3", "Bb3", "G3", "D4", "Bb3", "G3", "D4"], choir: ["D4", "G4", "Bb4"], timp: "G2", e: 0.80 },
    { bar: 24, sub: "A1", cello: "A2", pad: ["A3", "C#4", "E4", "G4"], osti: ["A3", "E3", "C#4", "A3", "E4", "C#4", "A3", "E4"], choir: ["E4", "A4", "C#5"], timp: "A2", e: 0.88 },
  ];

  for (const bm of biomeSpecs) {
    const t0 = barToBeat(bm.bar);
    const rollTrim = bm.bar === 24 ? 0.72 : 1.0;
    put(subNotes, t0, bm.sub, 3.85, (0.50 + (bm.bar - 20) * 0.03) * rollTrim, "bass");
    put(celloBass, t0, bm.cello, 3.85, (0.46 + (bm.bar - 20) * 0.04) * rollTrim, "bass");
    put(stringsPad, t0, bm.pad, 3.9, 0.34 + (bm.bar - 20) * 0.04, "accomp");
    ostiBar(ostiStrings, bm.bar, bm.osti, 0.5, [0.48 * bm.e + 0.12, 0.38 * bm.e + 0.10], "accomp");
    put(choirNotes, t0, bm.choir, 3.9, (0.28 + (bm.bar - 20) * 0.04) * rollTrim, "color");
    for (let q = 0; q < 4; q++) {
      put(kickNotes, t0 + q, "C4", 0.45, (0.36 + (bm.bar - 20) * 0.025 + q * 0.01) * rollTrim, "drum");
    }
    put(timpNotes, t0, bm.timp, 0.8, (0.34 + (bm.bar - 20) * 0.02) * rollTrim, "drum");
  }

  // Biome signature colors:
  // Lake (bar 20): flowing harp wave
  seq(harpNotes, barToBeat(20), "color", 0.34, [
    ["Bb3", 0.25], ["D4", 0.25], ["F4", 0.25], ["Bb4", 0.25], ["D5", 0.5], ["F5", 0.5],
    ["D5", 0.5], ["Bb4", 0.5], ["F4", 0.5], ["D4", 0.5],
  ]);
  // Ice (bar 22): high shimmering cryo-celesta + bell
  seq(celestaNotes, barToBeat(22), "color", 0.34, [
    ["Ab5", 0.5], ["Eb6", 0.5], ["C6", 0.5], ["Ab6", 0.5], ["G6", 0.5], ["Eb6", 0.5], ["C6", 0.5], ["Ab5", 0.5],
  ]);
  put(bellNotes, barToBeat(22), "Ab5", 2.0, 0.34, "color");
  // Blood-Moon Parapet (bars 23-24): controlled snare build + timpani roll rising into Boss I (leaves clear peak headroom for Bar 35!)
  for (let i = 0; i < 8; i++) put(snareNotes, barToBeat(23) + i * 0.5, "C4", 0.22, 0.20 + i * 0.02, "drum");
  for (let i = 0; i < 16; i++) put(snareNotes, barToBeat(24) + i * 0.25, "C4", 0.16, 0.20 + i * 0.015, "drum");
  put(timpNotes, barToBeat(24) + 1.5, "A2", 2.4, 0.24, "drum", { kind: "roll" });
  put(bellNotes, barToBeat(23) + 1.2, "D5", 2.2, 0.28, "color");

  // Bowed soaring melody arching over the Four Biomes (peaks at Ab5; saves A5/Bb5 for Bar 35!)
  seq(leadBow, barToBeat(20), "melody", 0.76, [
    ["Bb4", 1.0, 0.94], ["D5", 1.0, 1.0], ["F5", 1.5, 1.06], ["D5", 0.5, 0.96],
    ["Eb5", 1.0, 1.02], ["G5", 1.0, 1.06], ["F5", 1.5, 1.0], ["Eb5", 0.5, 0.96],
    ["Ab5", 1.5, 1.10], ["G5", 0.5, 1.04], ["Eb5", 1.0, 1.0], ["C5", 1.0, 0.94],
    ["D5", 1.0, 1.02], ["F5", 1.0, 1.06], ["G5", 1.5, 1.10], ["F5", 0.5, 1.02],
    ["E5", 1.0, 1.04], ["G5", 1.0, 1.08], ["F5", 0.5, 1.04], ["E5", 0.5, 1.02], ["C#5", 1.0, 1.0],
  ]);

  // =========================================================================
  // 8. BARS 25-31 (50.00-62.00s): Boss I (Matriarch 25-28) & Boss II (Rat King 28-31)
  //    Heavy epic hits, brass anthem theme, choir swells, relentless drive
  // =========================================================================
  const bossChords = ["Dm", "Bb", "A7", "Dm", "Eb", "A7"];
  const bossRoots = ["D", "Bb", "A", "D", "Eb", "A"];
  const bossPads: string[][] = [
    ["F3", "A3", "D4"],
    ["F3", "Bb3", "D4"],
    ["E3", "G3", "C#4"],
    ["F3", "A3", "D4"],
    ["G3", "Bb3", "Eb4"],
    ["E3", "G3", "C#4"],
  ];
  const bossOsti: string[][] = [
    ["D3", "F3", "A3", "D4", "D3", "F3", "A3", "D4"],
    ["Bb3", "D3", "F3", "Bb3", "D3", "F3", "Bb3", "F3"],
    ["A3", "C#3", "E3", "A3", "C#3", "E3", "A3", "E3"],
    ["D3", "F3", "A3", "D4", "D3", "Eb3", "F3", "A3"],
    ["Eb3", "G3", "Bb3", "Eb4", "Eb3", "G3", "Bb3", "Eb4"],
    ["A3", "C#3", "E3", "G3", "A3", "C#3", "E3", "A3"],
  ];

  // Clash cymbals on Boss I (bar 25) & Boss II (bar 28) arrivals
  put(hatNotes, barToBeat(25), "C4", 2.0, 0.72, "drum", { kind: "crash" });
  put(hatNotes, barToBeat(28), "C4", 2.0, 0.76, "drum", { kind: "crash" });
  put(bellNotes, barToBeat(25), "D5", 2.5, 0.44, "color");
  put(bellNotes, barToBeat(28), "D5", 2.5, 0.48, "color");

  for (let k = 0; k < 6; k++) {
    const b = 25 + k;
    const t0 = barToBeat(b);
    ch(b, bossChords[k]);
    const r = bossRoots[k];
    const subP = r === "Bb" || r === "A" ? `${r}1` : `${r}2`;
    const celP = `${r}2`;
    const timpP = r === "Eb" ? "Eb2" : r === "A" ? "A2" : r === "Bb" ? "Bb2" : "D2";

    put(subNotes, t0, subP, 3.85, 0.66, "bass");
    put(celloBass, t0, celP, 1.4, 0.64, "bass");
    put(celloBass, t0 + 1.5, celP, 1.4, 0.58, "bass");
    put(celloBass, t0 + 3.0, celP, 0.9, 0.62, "bass");

    put(stringsPad, t0, bossPads[k], 3.9, 0.38, "accomp");
    ostiBar(ostiStrings, b, bossOsti[k], 0.5, [0.58, 0.42, 0.48, 0.44, 0.56, 0.42, 0.48, 0.46], "accomp");
    put(choirNotes, t0, bossPads[k], 3.9, 0.32 + (k >= 3 ? 0.05 : 0), "color");

    // Heavy epic 3-3-2 hits (controlled beneath Bar 35 wing-sever climax!)
    const hits = [0, 0.75, 1.5, 2.0, 2.75, 3.5];
    for (const h of hits) {
      const v = h === 0 ? 0.62 : h === 2.0 ? 0.56 : 0.46;
      put(kickNotes, t0 + h, "C4", 0.45, v, "drum");
      if (h === 0 || h === 1.5 || h === 2.75) put(timpNotes, t0 + h, timpP, 0.6, v * 0.78, "drum");
    }
    put(snareNotes, t0 + 3.0, "C4", 0.3, 0.62, "drum");
    if (k === 2 || k === 5) {
      for (let i = 0; i < 8; i++) put(snareNotes, t0 + 2.0 + i * 0.25, "C4", 0.16, 0.36 + i * 0.045, "drum");
    }
    for (let s = 0; s < 8; s++) put(hatNotes, t0 + s * 0.5, "C4", 0.2, s % 2 === 0 ? 0.28 : 0.16, "drum");
  }

  // Boss brass anthem melody (heroic/dread Motif A transformed into rhythmic brass!)
  // Kept slightly leaner so Bar 35 wing-sever climax stands cleanly as the acoustic peak!
  seq(leadBrass, barToBeat(25), "melody", 0.68, [
    // Bar 25 (Dm)
    ["D4", 1.5, 0.96], ["F4", 0.5, 0.96], ["E4", 0.5, 0.94], ["D4", 1.0, 0.94], ["A4", 0.5, 1.00],
    // Bar 26 (Bb)
    ["Bb4", 1.5, 1.00], ["A4", 0.5, 0.96], ["G4", 1.0, 0.94], ["F4", 1.0, 0.92],
    // Bar 27 (A7)
    ["E4", 1.5, 0.96], ["A4", 0.5, 1.00], ["G4", 1.0, 0.96], ["C#5", 1.0, 1.02],
    // Bar 28 (Dm) — Rat King arrival higher octave drive
    ["D5", 1.5, 1.02], ["F5", 0.5, 1.04], ["E5", 0.5, 0.98], ["D5", 1.0, 0.98], ["Bb4", 0.5, 0.94],
    // Bar 29 (Eb) — Phrygian slash
    ["Eb5", 1.5, 1.02], ["D5", 0.5, 0.98], ["Bb4", 1.0, 0.94], ["G4", 1.0, 0.92],
    // Bar 30 (A7) — relentless climb into Shoebill
    ["A4", 1.0, 0.96], ["C#5", 0.5, 1.00], ["D5", 0.5, 1.02], ["E5", 1.5, 1.04], ["r", 0.5],
  ]);

  // =========================================================================
  // 9. BARS 31-34.5 (62.00-69.00s): Final Boss Hollow Shoebill Phase 1
  //    Bar 31 leaves subtle midband room for intercom PA ("Containment order 44")
  //    Bar 32.5 = sonic scream high piercing bowed line! Bar 33.5 = eagle dive!
  // =========================================================================
  ch(31, "Dm");
  ch(32, "Ab"); // tritone dread shadow
  ch(33, "Eb");
  ch(34, "A7");

  // Bar 31: eerie giant stride (pulls back slightly for intercom shock!)
  put(subNotes, barToBeat(31), "D2", 3.85, 0.58, "bass");
  put(celloBass, barToBeat(31), "D2", 3.85, 0.48, "bass");
  put(stringsPad, barToBeat(31), ["D3", "A3", "D4"], 3.9, 0.30, "accomp");
  put(timpNotes, barToBeat(31), "D2", 1.5, 0.62, "drum");
  put(timpNotes, barToBeat(31) + 2.0, "A2", 1.5, 0.54, "drum");
  put(kickNotes, barToBeat(31), "C4", 0.6, 0.62, "drum");
  put(kickNotes, barToBeat(31) + 2.0, "C4", 0.5, 0.52, "drum");

  // Bar 32 (64-66s): tritone dread + sonic scream at beat 130 (65.0s = bar 32.5)
  put(subNotes, barToBeat(32), "Ab1", 3.85, 0.60, "bass");
  put(celloBass, barToBeat(32), "Ab2", 3.85, 0.50, "bass");
  put(stringsPad, barToBeat(32), ["Ab3", "C4", "Eb4"], 3.9, 0.36, "accomp");
  ostiBar(ostiStrings, 32, ["Ab3", "Eb3", "Ab3", "C4", "Eb4", "C4", "Ab3", "Eb3"], 0.5, [0.54, 0.44, 0.56, 0.46, 0.60, 0.48, 0.54, 0.46], "accomp");
  put(choirNotes, barToBeat(32) + 2.0, ["Eb4", "Ab4", "C5"], 2.0, 0.38, "color");
  put(kickNotes, barToBeat(32), "C4", 0.4, 0.58, "drum");
  put(kickNotes, barToBeat(32) + 1.5, "C4", 0.4, 0.52, "drum");
  put(kickNotes, barToBeat(32) + 2.0, "C4", 0.4, 0.62, "drum");
  put(timpNotes, barToBeat(32) + 2.0, "Ab2", 1.8, 0.54, "drum", { kind: "roll" });

  // Bar 33 (66-68s): eagle dive slam at beat 134 (67.0s = bar 33.5)
  put(subNotes, barToBeat(33), "Eb2", 3.85, 0.62, "bass");
  put(celloBass, barToBeat(33), "Eb2", 3.85, 0.54, "bass");
  put(stringsPad, barToBeat(33), ["Eb3", "G3", "Bb3"], 3.9, 0.40, "accomp");
  ostiBar(ostiStrings, 33, ["Eb3", "Bb3", "G3", "Bb3", "Eb4", "Bb3", "G3", "Eb3"], 0.5, [0.58, 0.46, 0.54, 0.48, 0.64, 0.52, 0.58, 0.50], "accomp");
  put(choirNotes, barToBeat(33), ["Eb4", "G4", "Bb4"], 3.9, 0.40, "color");
  put(kickNotes, barToBeat(33), "C4", 0.4, 0.62, "drum");
  put(kickNotes, barToBeat(33) + 1.0, "C4", 0.4, 0.56, "drum");
  put(kickNotes, barToBeat(33) + 2.0, "C4", 0.5, 0.68, "drum");
  put(hatNotes, barToBeat(33) + 2.0, "C4", 1.5, 0.56, "drum", { kind: "crash" });
  put(timpNotes, barToBeat(33) + 2.0, "Eb2", 1.2, 0.60, "drum");
  put(snareNotes, barToBeat(33) + 3.0, "C4", 0.3, 0.54, "drum");

  // BowedSolo eerie hovering motif -> piercing scream on bar 32.5 -> diving gliss fall on 33.5
  seq(leadBow, barToBeat(31), "melody", 0.72, [
    ["D5", 2.0, 0.80], ["r", 2.0],
    ["Eb5", 1.5, 0.88], ["r", 0.5], ["G5", 1.5, 1.08], ["F5", 0.5, 1.0], // Sonic Scream!
    ["G5", 1.0, 1.02], ["Eb5", 1.0, 0.98], ["C#5", 1.0, 1.02], ["D5", 0.5, 0.96], ["r", 0.5], // Eagle dive!
  ]);

  // =========================================================================
  // 10. BAR 34 (68.00-70.00s): `SEVER ITS WING` lead-in & DRAMATIC BREATH
  //     Beats 136-138.5 swell hard -> beats 138.5-140 (69.25-70.00s) HARD STOP BREATH!
  // =========================================================================
  put(subNotes, barToBeat(34), "A1", 2.2, 0.54, "bass");
  put(celloBass, barToBeat(34), "A2", 2.2, 0.52, "bass");
  put(stringsPad, barToBeat(34), ["A3", "C#4", "E4", "G4"], 2.3, 0.46, "accomp");
  put(choirNotes, barToBeat(34), ["A3", "E4", "G4"], 2.3, 0.42, "color");
  put(kickNotes, barToBeat(34), "C4", 0.4, 0.56, "drum");
  put(kickNotes, barToBeat(34) + 1.0, "C4", 0.4, 0.60, "drum");
  put(timpNotes, barToBeat(34), "A2", 2.2, 0.30, "drum", { kind: "roll" });
  for (let i = 0; i < 8; i++) put(snareNotes, barToBeat(34) + i * 0.25, "C4", 0.14, 0.26 + i * 0.03, "drum");
  // Slight taper on Bar 34 leadBrass so Bar 35 wing-sever explodes upward
  put(leadBrass, barToBeat(34), ["A4", "E5"], 2.2, 0.48, "melody");
  // Dramatic breath from beat 138.5 to 140.0 (69.25s..70.00s) -> total suspense before slam!

  // =========================================================================
  // 11. BARS 35-39 (70.00-78.00s): PEAK CLIMAX — WING-SEVER SLAM & PHASE 2
  //     Bar 35 downbeat (70.00s, 67.3% through) = ABSOLUTE LOUDEST MOMENT!
  // =========================================================================
  const p2Chords = ["Dm", "Bb", "Gm", "A7"];
  const p2Roots = ["D", "Bb", "G", "A"];
  const p2Pads: string[][] = [
    ["D3", "A3", "D4", "F4"],
    ["D3", "F3", "Bb3", "D4"],
    ["D3", "G3", "Bb3", "D4"],
    ["E3", "G3", "C#4", "E4"],
  ];
  const p2Osti: string[][] = [
    ["D3", "F3", "A3", "D4", "F4", "D4", "A3", "F3", "D3", "F3", "A3", "D4", "F4", "D4", "A3", "F3"],
    ["Bb3", "D3", "F3", "Bb3", "D4", "Bb3", "F3", "D3", "Bb3", "D3", "F3", "Bb3", "D4", "Bb3", "F3", "D3"],
    ["G3", "Bb3", "D3", "G3", "Bb3", "G3", "D3", "Bb3", "G3", "Bb3", "D3", "G3", "Bb3", "G3", "D3", "Bb3"],
    ["A3", "C#3", "E3", "A3", "C#4", "A3", "E3", "C#3", "A3", "E3", "C#4", "E4", "r", "r", "r", "r"],
  ];

  // Wing-sever downbeat impact (70.00s) — slight roll stagger keeps peak musical
  put(hatNotes, barToBeat(35), "C4", 2.5, 0.98, "drum", { kind: "crash" });
  put(bellNotes, barToBeat(35), "D5", 3.5, 0.72, "color");
  put(pianoNotes, barToBeat(35), ["D2", "D3", "A3", "F4"], 1.5, 0.86, "accomp", { roll: 0.015 });

  for (let k = 0; k < 4; k++) {
    const b = 35 + k;
    const t0 = barToBeat(b);
    ch(b, p2Chords[k]);
    const r = p2Roots[k];
    const subP = r === "Bb" || r === "A" || r === "G" ? `${r}1` : `${r}2`;
    const celP = `${r}2`;
    const timpP = r === "A" ? "A2" : r === "G" ? "G2" : r === "Bb" ? "Bb2" : "D2";
    const fadeTail = k === 3 ? 0.72 : 1.0;

    // Bar 35 is the single tallest momentary peak; bars 36-38 taper slightly under bar 35 so ARC hits 70.0s!
    const peakBoost = k === 0 ? 1.0 : k === 1 ? 0.72 : k === 2 ? 0.68 : 0.58;

    put(subNotes, t0, subP, k === 3 ? 2.6 : 3.9, 0.98 * peakBoost, "bass");
    put(celloBass, t0, celP, 1.4, 0.96 * peakBoost, "bass");
    if (k < 3) {
      put(celloBass, t0 + 1.5, celP, 1.4, 0.80 * peakBoost, "bass");
      put(celloBass, t0 + 3.0, celP, 0.9, 0.82 * peakBoost, "bass");
    } else {
      put(celloBass, t0 + 1.5, celP, 1.2, 0.66, "bass");
    }

    put(stringsPad, t0, p2Pads[k], k === 3 ? 2.8 : 3.9, 0.74 * peakBoost, "accomp");
    ostiBar(ostiStrings, b, p2Osti[k], 0.25, [0.84 * peakBoost, 0.62 * peakBoost, 0.70 * peakBoost, 0.64 * peakBoost], "accomp");
    put(choirNotes, t0, p2Pads[k].slice(1), k === 3 ? 2.8 : 3.9, 0.94 * peakBoost, "color");

    // Relentless double-impact climax percussion (bar 35 downbeat staggered kick/timp so peak stays musical!)
    const hits = k === 3 ? [0, 0.75, 1.5, 2.0] : [0, 0.75, 1.5, 2.0, 2.75, 3.5];
    for (const h of hits) {
      const hv = (h === 0 ? 1.0 : h === 2.0 ? 0.86 : 0.72) * peakBoost;
      put(kickNotes, t0 + (k === 0 && h === 0 ? 0.04 : h), "C4", 0.45, hv, "drum");
      if (h === 0 || h === 1.5 || h === 2.75) {
        put(timpNotes, t0 + h, timpP, 0.7, (k === 0 && h === 0 ? 1.0 : hv * 0.88), "drum");
      }
    }
    if (k < 3) {
      put(snareNotes, t0 + 1.0, "C4", 0.25, 0.52 * peakBoost, "drum");
      put(snareNotes, t0 + 3.0, "C4", 0.3, 0.80 * peakBoost, "drum");
      for (let s = 0; s < 8; s++) put(hatNotes, t0 + s * 0.5, "C4", 0.18, (s % 2 === 0 ? 0.38 : 0.20) * fadeTail, "drum");
    } else {
      // Final climax hit fades down into Funeral Walk breakdown
      put(snareNotes, t0 + 2.0, "C4", 0.3, 0.48, "drum");
    }
  }

  // Blazing peak brass melody — HIGHEST note of the piece (A5) reserved for Bar 35 wing-sever climax!
  seq(leadBrass, barToBeat(35), "melody", 1.0, [
    // Bar 35 (Dm) — wing-sever anthem peak!
    ["F5", 0.5, 1.0], ["A5", 1.5, 1.0], ["G5", 0.5, 0.96], ["F5", 0.5, 0.92], ["E5", 1.0, 0.90],
    // Bar 36 (Bb)
    ["D5", 1.5, 0.84], ["F5", 0.5, 0.82], ["G5", 1.0, 0.82], ["F5", 1.0, 0.78],
    // Bar 37 (Gm)
    ["Bb4", 1.0, 0.76], ["D5", 1.0, 0.78], ["G5", 1.0, 0.80], ["F5", 1.0, 0.76],
    // Bar 38 (A7) — exhausts down into grieving breakdown
    ["E5", 1.5, 0.72], ["D5", 0.5, 0.66], ["C#5", 1.0, 0.58], ["r", 1.0],
  ]);

  // =========================================================================
  // 12. BARS 39-43 (78.00-86.00s): P13 Funeral Walk & R17 Archive Truth
  //     Drums & heavy bass DROP OUT cleanly! Grieving piano + solo bowed Motif A
  // =========================================================================
  ch(39, "Dm");
  ch(40, "C/E");
  ch(41, "F");
  ch(42, "Dm");

  // Feather-light weeping string halo (NO sub, NO heavy cellos, NO drums!)
  put(stringsPad, barToBeat(39), ["D4", "F4", "A4"], 3.9, 0.19, "accomp");
  put(stringsPad, barToBeat(40), ["C4", "E4", "G4"], 3.9, 0.18, "accomp");
  put(stringsPad, barToBeat(41), ["C4", "F4", "A4"], 3.9, 0.20, "accomp");
  put(stringsPad, barToBeat(42), ["D4", "F4", "A4"], 3.3, 0.16, "accomp"); // brief breath before Title Slam!

  // Grieving piano arpeggios (delicate, open, wide — zero low-register mud)
  seq(pianoNotes, barToBeat(39), "accomp", 0.44, [
    ["D3", 1.0, 0.9], ["A3", 1.0, 0.7], ["F4", 1.0, 0.8], ["A3", 1.0, 0.65],
    ["E3", 1.0, 0.85], ["C4", 1.0, 0.68], ["G4", 1.0, 0.75], ["C4", 1.0, 0.62],
    ["F3", 1.0, 0.88], ["C4", 1.0, 0.72], ["A4", 1.0, 0.80], ["C4", 1.0, 0.65],
    ["D3", 1.0, 0.82], ["A3", 1.0, 0.62], ["D4", 1.0, 0.70], ["r", 1.0],
  ]);

  // Solo bowed violin echoes Bar 2 Motif A transformed (slower, tender, grieving)
  seq(leadBow, barToBeat(39), "melody", 0.62, [
    ["F5", 1.5, 0.96], ["E5", 0.5, 0.90], ["D5", 1.5, 0.92], ["A4", 0.5, 0.82],
    ["G4", 1.5, 0.86], ["C5", 1.0, 0.92], ["Bb4", 1.0, 0.88], ["A4", 0.5, 0.84],
    ["F4", 1.0, 0.84], ["A4", 1.0, 0.90], ["C5", 1.5, 0.96], ["Bb4", 0.5, 0.84],
    ["A4", 1.5, 0.86], ["G4", 0.5, 0.78], ["F4", 1.0, 0.72], ["r", 1.0],
  ]);

  // Single pale archive tear-drop bells (bars 41-42)
  put(celestaNotes, barToBeat(41) + 2.0, "A5", 1.0, 0.24, "color");
  put(celestaNotes, barToBeat(42) + 1.0, "F5", 1.0, 0.22, "color");
  put(celestaNotes, barToBeat(42) + 2.0, "D5", 1.0, 0.18, "color");

  // =========================================================================
  // 13. BARS 43-47 (86.00-94.00s): Luminous Title Slash `THE LOST HUSK`
  //     Massive resonant arrival chord at 86.00s decaying organically with shimmer
  // =========================================================================
  ch(43, "Dmadd9");
  ch(45, "Bbmaj7");
  ch(46, "Dm");

  // Resonant arrival strike (intentionally slightly softer than Bar 35 wing-sever peak!)
  put(subNotes, barToBeat(43), "D2", 7.8, 0.60, "bass");
  put(subNotes, barToBeat(45), "Bb1", 3.9, 0.44, "bass");
  put(subNotes, barToBeat(46), "D2", 3.9, 0.42, "bass");

  put(celloBass, barToBeat(43), "D2", 7.8, 0.50, "bass");
  put(celloBass, barToBeat(45), "Bb2", 3.9, 0.36, "bass");
  put(celloBass, barToBeat(46), "D2", 3.9, 0.34, "bass");

  put(pianoNotes, barToBeat(43), ["D2", "A2", "E3", "F3", "A3", "D4"], 4.0, 0.72, "accomp", { roll: 0.032 });
  put(pianoNotes, barToBeat(45), ["Bb2", "F3", "A3", "D4"], 3.8, 0.48, "accomp", { roll: 0.03 });
  put(pianoNotes, barToBeat(46), ["D2", "A2", "F3", "D4"], 3.8, 0.42, "accomp", { roll: 0.03 });

  put(stringsPad, barToBeat(43), ["D3", "A3", "E4", "F4"], 7.8, 0.44, "accomp");
  put(stringsPad, barToBeat(45), ["Bb3", "D4", "F4", "A4"], 3.9, 0.34, "accomp");
  put(stringsPad, barToBeat(46), ["D3", "A3", "D4", "F4"], 3.9, 0.30, "accomp");

  // Cathedral luminous bell & choir "ao" shimmer
  put(bellNotes, barToBeat(43), ["D5", "A5"], 4.5, 0.56, "color");
  put(bellNotes, barToBeat(45), "F5", 3.0, 0.28, "color");
  put(choirNotes, barToBeat(43), ["A3", "D4", "F4"], 7.6, 0.46, "color");
  put(choirNotes, barToBeat(45), ["D4", "F4", "A4"], 3.9, 0.30, "color");
  put(choirNotes, barToBeat(46), ["A3", "D4", "F4"], 3.8, 0.24, "color");

  // Soft ceremonial boom kick + single timpani D2 + shimmer cymbal
  put(kickNotes, barToBeat(43), "C4", 1.2, 0.68, "drum");
  put(timpNotes, barToBeat(43), "D2", 2.8, 0.64, "drum");
  put(hatNotes, barToBeat(43), "C4", 2.2, 0.38, "drum", { kind: "crash" });

  // Luminous harp descending silk-slash shimmer across the title hold
  seq(harpNotes, barToBeat(43), "color", 0.34, [
    ["A5", 0.5, 1.0], ["F5", 0.5, 0.9], ["E5", 0.5, 0.85], ["D5", 0.5, 0.82],
    ["A4", 0.5, 0.72], ["F4", 0.5, 0.66], ["E4", 0.5, 0.62], ["D4", 0.5, 0.58],
    ["r", 1.0], ["A4", 0.5, 0.55], ["D5", 0.5, 0.6], ["E5", 0.5, 0.58], ["F5", 0.5, 0.56], ["A5", 1.0, 0.5],
    ["Bb4", 0.5, 0.52], ["D5", 0.5, 0.5], ["F5", 0.5, 0.48], ["A5", 0.5, 0.46], ["F5", 0.5, 0.42], ["D5", 0.5, 0.38], ["Bb4", 1.0, 0.35],
    ["A4", 0.5, 0.36], ["F4", 0.5, 0.32], ["D4", 1.0, 0.3], ["r", 2.0],
  ]);

  // Noble horn/bowed melody whisper holds luminous D5 -> E5 -> F5 -> D5
  seq(leadBow, barToBeat(43), "melody", 0.68, [
    ["D5", 2.5, 1.0], ["E5", 0.5, 0.92], ["F5", 1.0, 0.96],
    ["E5", 2.0, 0.86], ["D5", 2.0, 0.82],
    ["F5", 2.0, 0.76], ["E5", 1.0, 0.70], ["D5", 1.0, 0.66],
    ["D5", 3.0, 0.58], ["r", 1.0],
  ]);

  // =========================================================================
  // 14. BARS 47-52 (94.00-104.00s): Whispered Mist Coda
  //     Solo dark tonic pedal, distant Motif A whisper, dying cleanly by 103.5s
  // =========================================================================
  ch(47, "Dm");
  ch(50, "Dm");

  // Tonic pedal fades gently away before 103.5s (beat 207 = 103.5s)
  put(subNotes, barToBeat(47), "D2", 10.5, 0.28, "bass");
  put(celloBass, barToBeat(47), "D2", 9.0, 0.20, "bass");
  put(stringsPad, barToBeat(47), ["A3", "D4"], 8.5, 0.14, "accomp");

  // Delicate dying piano heartbeat droplets keep mist alive
  seq(pianoNotes, barToBeat(47), "accomp", 0.26, [
    ["D3", 1.0, 0.9], ["A3", 1.0, 0.7], ["r", 2.0],
    ["D3", 1.0, 0.75], ["F3", 1.0, 0.65], ["r", 2.0],
    ["D3", 1.5, 0.6], ["r", 2.5],
    ["D3", 2.0, 0.48], ["r", 2.0],
    ["r", 4.0],
  ]);

  // Final distant whisper of Motif A settling on tonic D5 at bar 50 (100.00s)
  seq(leadBow, barToBeat(48), "melody", 0.36, [
    ["D5", 1.0, 0.9], ["Eb5", 0.5, 0.85], ["F5", 1.0, 0.88], ["r", 0.5], ["E5", 1.0, 0.78],
    ["D5", 2.0, 0.70], ["A4", 1.0, 0.58], ["D5", 1.0, 0.52],
    ["D5", 2.5, 0.42], ["r", 1.5],
  ]);

  // Dying celesta / harp shimmer -> final single tonic bell whisper at 99.0s (beat 198)
  seq(celestaNotes, barToBeat(47), "color", 0.22, [
    ["r", 1.5], ["A5", 0.5, 0.85], ["r", 1.0], ["F5", 0.5, 0.75], ["r", 0.5],
    ["r", 1.5], ["Eb5", 0.5, 0.72], ["r", 2.0],
    ["r", 2.0], ["D5", 1.0, 0.65], ["r", 1.0],
    ["D5", 1.5, 0.52], ["r", 2.5],
    ["r", 4.0],
  ]);
  put(bellNotes, barToBeat(49) + 2.0, "D5", 2.8, 0.16, "color");

  // Plan sections: constant dyn keeps perform.ts from injecting auto-caesura time stretches!
  const sections: Section[] = [
    { id: "open_r1", bars: 8, mood: "tension", key: "D", mode: "phrygian", melody: ["drone", "stepwise"], dyn: [0.74, 0.74], ending: "tail" },
    { id: "stalk_hook", bars: 12, mood: "tension", key: "D", mode: "aeolian", melody: ["ostinato", "hook"], dyn: [0.74, 0.74], ending: "tail" },
    { id: "biomes", bars: 5, mood: "tension", key: "G", mode: "phrygian", melody: ["sequence", "stepwise"], dyn: [0.74, 0.74], ending: "tail" },
    { id: "boss_climax", bars: 14, mood: "tension", key: "D", mode: "harmonicMinor", melody: ["hook", "ostinato"], dyn: [0.74, 0.74], ending: "tail" },
    { id: "funeral_coda", bars: 13, mood: "tension", key: "D", mode: "aeolian", melody: ["themeTransformation", "drone"], dyn: [0.74, 0.74], ending: "tail" },
  ];

  // Mix parts with careful send hygiene (reverb guard: worst bar tail <= -10 dB vs dry)
  // and crisp presence separation so melody beats backing 500 Hz - 4 kHz by >= 3 dB in >= 80% of bars.
  const parts: Part[] = [
    {
      id: "leadBow",
      inst: "bowedSolo",
      role: "melody",
      notes: leadBow,
      gainDb: 5.5,
      pan: -0.05,
      send: 0.22,
      opts: { attack: 0.08, vibrato: 16, pressure: 0.58 },
    },
    {
      id: "leadBrass",
      inst: "brass",
      role: "melody",
      notes: leadBrass,
      gainDb: 4.5,
      pan: 0.04,
      send: 0.20,
      opts: { attack: 0.055, bright: 1.05, players: 4, width: 0.45 },
    },
    {
      id: "stringsPad",
      inst: "strings",
      role: "accomp",
      notes: stringsPad,
      gainDb: -7.0,
      send: 0.24,
      opts: { attack: 0.55, release: 1.1, bright: 0.60, width: 0.85 },
    },
    {
      id: "ostiStrings",
      inst: "strings",
      role: "accomp",
      notes: ostiStrings,
      gainDb: -7.5,
      send: 0.12,
      opts: { attack: 0.012, release: 0.09, bright: 0.72, width: 0.65 },
    },
    {
      id: "celloBass",
      inst: "strings",
      role: "bass",
      notes: celloBass,
      gainDb: -2.5,
      send: 0.08,
      opts: { attack: 0.18, release: 0.8, bass: true, bright: 0.50 },
    },
    {
      id: "sub",
      inst: "sub",
      role: "bass",
      notes: subNotes,
      gainDb: -6.0,
      send: 0.0,
      opts: { cut: 115 },
    },
    {
      id: "choir",
      inst: "choir",
      role: "color",
      notes: choirNotes,
      gainDb: -12.0,
      send: 0.22,
      opts: { vowel: "ao", attack: 0.45, release: 1.1, width: 0.85 },
    },
    {
      id: "piano",
      inst: "piano",
      role: "accomp",
      notes: pianoNotes,
      gainDb: -2.5,
      send: 0.18,
    },
    {
      id: "harp",
      inst: "harp",
      role: "color",
      notes: harpNotes,
      gainDb: -2.0,
      send: 0.20,
    },
    {
      id: "celesta",
      inst: "celesta",
      role: "color",
      notes: celestaNotes,
      gainDb: -4.0,
      send: 0.22,
    },
    {
      id: "bell",
      inst: "fmBell",
      role: "color",
      notes: bellNotes,
      gainDb: -3.5,
      send: 0.22,
      opts: { ratio: 2.4, width: 0.55 },
    },
    {
      id: "kick",
      inst: "kick",
      role: "drum",
      notes: kickNotes,
      gainDb: -5.5,
      send: 0.08,
      opts: { soft: 0.9 },
    },
    {
      id: "snare",
      inst: "snare",
      role: "drum",
      notes: snareNotes,
      gainDb: -5.5,
      send: 0.14,
    },
    {
      id: "timpani",
      inst: "timpani",
      role: "drum",
      notes: timpNotes,
      gainDb: -7.5,
      send: 0.12,
      opts: { decay: 1.4 },
    },
    {
      id: "hat",
      inst: "hat",
      role: "drum",
      notes: hatNotes,
      gainDb: -4.0,
      send: 0.12,
    },
  ];

  // Exact arrangement map matching the 20-shot picture cuts
  const arrangement = [
    { id: "cold_open", kind: "intro", from: 0, bars: 2 },
    { id: "r1_wake", kind: "intro", from: 2, bars: 3 },
    { id: "r_sci", kind: "verse", from: 5, bars: 3 },
    { id: "p2_stalk", kind: "groove", from: 8, bars: 2 },
    { id: "world_map", kind: "build", from: 10, bars: 3 },
    { id: "rat_bat_prison", kind: "hook", from: 13, bars: 7 },
    { id: "four_biomes", kind: "build", from: 20, bars: 5 },
    { id: "boss_1_2", kind: "drop", from: 25, bars: 6 },
    { id: "shoebill_p1", kind: "hook", from: 31, bars: 3 },
    { id: "sever_breath", kind: "breath", from: 34, bars: 1 },
    { id: "shoebill_p2", kind: "drop", from: 35, bars: 4 },
    { id: "funeral_truth", kind: "breakdown", from: 39, bars: 4 },
    { id: "title_slash", kind: "swell", from: 43, bars: 4 },
    { id: "mist_coda", kind: "outro", from: 47, bars: 5 },
  ];

  // Sanity guard: confirm total bars match 52
  const sumBars = sections.reduce((acc, s) => acc + s.bars, 0);
  if (sumBars !== TOTAL_BARS) {
    throw new Error(`trailerScore bar mismatch: got ${sumBars}, expected ${TOTAL_BARS}`);
  }

  return {
    title: "The Lost Husk (Official 4K Trailer Score)",
    seed: 77701,
    tail: 3.5,
    harmony,
    parts,
    arrangement,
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
