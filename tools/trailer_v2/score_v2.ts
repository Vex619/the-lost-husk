// Original 96.000-second score for Official Reveal Trailer v2 of The Lost Husk.
// Pure physical-model synthesis via anidoodle's music.mjs engine (modeled voices, zero downloads).
//
// Locked Timeline: 120.0 BPM, 4/4, 2.000 s/bar, 0.500 s/beat, 48 bars = 96.000 s exact.
// Key/Mode center: E minor (distinct from v1 D minor for guaranteed novelty):
//   - Act I  (Bars  0- 8, 0.0-18.0s): E Phrygian   — breathing dread, cello + solo bowed motif + glass harmonics
//   - Act II (Bars  9-20, 18.0-42.0s): E Aeolian/Phrygian — taut pizzicato + spiccato drive + crisp clicks + 4-biome build
//   - Act III(Bars 21-27, 42.0-56.0s): Zero-Light Void (breath) — dead air 42.0-44.5s, ultra-faint sub pulses 44.5-55.5s
//   - Surge  (Bars 28-29, 56.0-60.0s): E Harmonic Minor explosion at EXACT beat 113.5 (56.750s, portal_frame=135)
//   - Act IV (Bars 30-37, 60.0-76.0s): E Harmonic Minor relentless double-time war percussion + brass + choir
//   - Sever  (Bar  38+,   76.0-78.5s): Wing-Sever Mute (breath) — COMPLETE score silence at EXACT beat 152.0 (76.000s)
//   - Climax (Bars 39.25-41, 78.5-84.0s): Maximum Phase 2 climax (brass B5 peak) cutting dead at 84.000s
//   - Title  (Bars 42-45, 84.0-92.0s): Resonant low brass + cathedral bell + piano + choir Em(add9) decaying to 90.5s
//   - Coda   (Bars 46-47, 92.0-96.0s): Whisper-thin ghost harmonic (breath) dying by 94.2s
//
// rubato: 0, ritard: 1, constant dyn: [0.74, 0.74] so every written beat b lands at EXACTLY b * 0.500 s.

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
const BPB = 4; // 4/4 -> 2.000 s/bar, 0.500 s/beat
const TOTAL_BARS = 48; // 48 * 2.000 s = 96.000 s exact

const barToBeat = (bar: number): number => bar * BPB;

type Tok = [string | string[], number, number?];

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

const ostiBar = (
  out: Note[],
  bar: number,
  pattern: string[],
  stepBeats: number,
  vels: number[],
  role: Role,
  durFactor = 0.85
): void => {
  const t0 = barToBeat(bar);
  for (let i = 0; i < pattern.length; i++) {
    const nm = pattern[i];
    if (nm === "r") continue;
    put(out, t0 + i * stepBeats, nm, stepBeats * durFactor, vels[i % vels.length], role);
  }
};

export const trailerScoreV2 = (): Piece => {
  const leadBow: Note[] = [];     // solo bowed violin — haunting E Phrygian motif & portal soar
  const leadBrass: Note[] = [];   // dark horn/brass section — Act IV climax & title slam
  const stringsPad: Note[] = [];  // wide dark string ensemble chords
  const ostiStrings: Note[] = []; // crisp spiccato rhythmic string engine
  const pizzStrings: Note[] = []; // taut Act II pizzicato drive
  const celloBass: Note[] = [];   // bowed low cello/bass pedal & riffs
  const subNotes: Note[] = [];    // deep sine sub anchor
  const choirNotes: Note[] = [];  // eerie formant choir ("uoa")
  const pianoNotes: Note[] = [];  // dark ceremonial title slam & sparse Act I drops
  const harpNotes: Note[] = [];   // glass-like cavern reflections
  const celestaNotes: Note[] = [];// cold glass harmonics & Black-Ice shimmer
  const bellNotes: Note[] = [];   // dark cathedral FM bell
  const kickNotes: Note[] = [];   // concert bass drum
  const snareNotes: Note[] = [];  // crisp cross-stick clicks & war snare
  const timpNotes: Note[] = [];   // tuned concert timpani
  const hatNotes: Note[] = [];    // tight pulse & crash cymbals

  const harmony: Chord[] = [];
  const ch = (bar: number, name: string, beatOff = 0): void => {
    harmony.push({ t: barToBeat(bar) + beatOff, name });
  };

  // =========================================================================
  // ACT I — BREATHING DREAD (Bars 0-8, 0.000-18.000s, E Phrygian)
  // Negative space, sparse bowed low strings, glass harmonics, haunting motif
  // =========================================================================
  ch(0, "Em");
  ch(1, "F/E");
  ch(2, "Em");
  ch(3, "F");
  ch(4, "Em");
  ch(5, "C");
  ch(6, "F");
  ch(7, "Em");
  ch(8, "B7");

  // Bars 0-1 (0.0-4.0s): Cold black bloom — solitary bell + bowed E2 drone + glass harmonic
  put(subNotes, barToBeat(0) + 0.2, "E2", 7.6, 0.34, "bass");
  put(celloBass, barToBeat(0) + 0.2, "E2", 7.4, 0.28, "bass");
  put(bellNotes, barToBeat(0) + 0.15, "E5", 3.6, 0.36, "color");
  put(stringsPad, barToBeat(0) + 0.6, ["B3", "E4"], 3.4, 0.16, "accomp");
  put(stringsPad, barToBeat(1), ["A3", "C4", "F4"], 3.8, 0.18, "accomp");

  seq(celestaNotes, barToBeat(0), "color", 0.24, [
    ["r", 1.5], ["B5", 0.5, 0.9], ["r", 2.0],
    ["r", 0.5], ["F6", 0.5, 0.8], ["E6", 0.5, 0.72], ["r", 2.5],
  ]);

  // Bars 2-4 (4.0-10.0s): Lantern boundary — E Phrygian motif stated softly on solo violin
  put(subNotes, barToBeat(2), "E2", 3.8, 0.26, "bass");
  put(subNotes, barToBeat(3), "F2", 3.8, 0.26, "bass");
  put(subNotes, barToBeat(4), "E2", 3.8, 0.28, "bass");
  put(celloBass, barToBeat(2), "E2", 3.8, 0.24, "bass");
  put(celloBass, barToBeat(3), "F2", 3.8, 0.24, "bass");
  put(celloBass, barToBeat(4), "E2", 3.8, 0.26, "bass");

  put(stringsPad, barToBeat(2), ["G3", "B3", "E4"], 3.6, 0.16, "accomp");
  put(stringsPad, barToBeat(3), ["A3", "C4", "F4"], 3.6, 0.17, "accomp");
  put(stringsPad, barToBeat(4), ["G3", "B3", "E4"], 3.6, 0.16, "accomp");

  // Signature "Husk V2 Phrygian Cell": E5 -> F5 sigh -> G5 -> B4 -> C5 -> B4 -> F4 -> E4
  seq(leadBow, barToBeat(2), "melody", 0.48, [
    ["r", 1.0], ["E5", 1.0, 0.92], ["F5", 0.5, 1.0], ["G5", 1.0, 1.04], ["r", 0.5],
    ["r", 0.5], ["F5", 1.0, 0.96], ["E5", 0.5, 0.9], ["B4", 1.5, 0.88], ["r", 0.5],
    ["C5", 1.0, 0.92], ["B4", 0.5, 0.88], ["G4", 1.0, 0.86], ["r", 1.5],
  ]);

  // Sparse cold harp droplets inside breathing space
  seq(harpNotes, barToBeat(2), "color", 0.24, [
    ["E4", 0.5, 0.85], ["r", 2.0], ["B4", 0.5, 0.72], ["r", 1.0],
    ["F4", 0.5, 0.82], ["r", 2.0], ["C5", 0.5, 0.7], ["r", 1.0],
    ["E4", 0.5, 0.8], ["r", 1.5], ["G4", 0.5, 0.72], ["r", 1.5],
  ]);

  // Bars 5-6 (10.0-14.0s): Passive Choir preview -> stark card LIGHT IS SAFETY (13.5s)
  put(subNotes, barToBeat(5), "C2", 3.8, 0.28, "bass");
  put(subNotes, barToBeat(6), "F2", 3.0, 0.28, "bass");
  put(celloBass, barToBeat(5), "C2", 3.8, 0.24, "bass");
  put(celloBass, barToBeat(6), "F2", 2.8, 0.24, "bass");
  put(stringsPad, barToBeat(5), ["G3", "C4", "E4"], 3.6, 0.18, "accomp");
  put(stringsPad, barToBeat(6), ["A3", "C4", "F4"], 2.8, 0.18, "accomp");

  seq(leadBow, barToBeat(5), "melody", 0.52, [
    ["r", 0.5], ["G5", 1.0, 1.0], ["F5", 0.5, 0.96], ["E5", 1.5, 0.94], ["r", 0.5],
    ["A5", 1.0, 1.02], ["F5", 1.0, 0.96], ["E5", 1.0, 0.9], ["r", 1.0],
  ]);
  put(bellNotes, barToBeat(6) + 3.0, "E5", 2.5, 0.30, "color"); // 13.500s card glint
  put(celestaNotes, barToBeat(6) + 3.0, "B5", 1.0, 0.26, "color");

  // Bars 7-8 (14.0-18.0s): Card breath -> corpse consume hook (15.5s) & shapeshift launch
  put(subNotes, barToBeat(7), "E2", 3.8, 0.36, "bass");
  put(subNotes, barToBeat(8), "B1", 3.8, 0.42, "bass");
  put(celloBass, barToBeat(7), "E2", 3.8, 0.30, "bass");
  put(celloBass, barToBeat(8), "B2", 3.8, 0.36, "bass");
  put(stringsPad, barToBeat(7), ["B3", "E4", "G4"], 3.6, 0.20, "accomp");
  put(stringsPad, barToBeat(8), ["B3", "D#4", "F#4"], 3.4, 0.24, "accomp");

  // Sparse half-time pulse enters Bar 7 beat 3 (15.5s hook)
  put(kickNotes, barToBeat(7) + 3.0, "C4", 0.5, 0.36, "drum");
  put(kickNotes, barToBeat(8) + 0.0, "C4", 0.5, 0.40, "drum");
  put(kickNotes, barToBeat(8) + 2.0, "C4", 0.5, 0.46, "drum");
  put(snareNotes, barToBeat(8) + 3.0, "C4", 0.2, 0.24, "drum", { kind: "cross" });
  put(snareNotes, barToBeat(8) + 3.5, "C4", 0.2, 0.32, "drum", { kind: "cross" });

  // Taut pickup pizz into Act II downbeat (18.0s)
  seq(pizzStrings, barToBeat(8), "accomp", 0.38, [
    ["r", 1.0], ["B3", 0.5, 0.78], ["r", 0.5], ["F#3", 0.5, 0.85], ["B3", 0.5, 0.92], ["D#4", 0.5, 1.0], ["B3", 0.5, 1.05],
  ]);
  seq(leadBow, barToBeat(8), "melody", 0.58, [
    ["r", 0.5], ["F#5", 0.5, 0.96], ["G5", 0.5, 1.0], ["F#5", 1.0, 0.96], ["D#5", 1.0, 1.02], ["E5", 0.5, 1.06],
  ]);

  // =========================================================================
  // ACT II — KINETIC MOMENTUM (Bars 9-20, 18.000-42.000s, E Aeolian/Phrygian)
  // Taut pizzicato + driving cello ostinato + crisp clicks synced to cuts
  // =========================================================================
  const act2Chords = ["Em", "C", "Am", "F", "Em", "B7", "Em", "C", "Am", "Bb", "B7", "B7"];
  const act2Roots = ["E", "C", "A", "F", "E", "B", "E", "C", "A", "Bb", "B", "B"];
  const act2Pads: string[][] = [
    ["G3", "B3", "E4"], ["G3", "C4", "E4"], ["A3", "C4", "E4"], ["A3", "C4", "F4"],
    ["G3", "B3", "E4"], ["F#3", "B3", "D#4"], ["G3", "B3", "E4"], ["G3", "C4", "E4"],
    ["A3", "C4", "E4"], ["Bb3", "D4", "F4"], ["F#3", "B3", "D#4"], ["A3", "B3", "D#4"],
  ];
  const act2Pizz: string[][] = [
    ["E3", "B3", "G3", "E3", "B3", "E4", "G3", "B3"],
    ["C3", "G3", "E3", "C3", "G3", "E4", "C4", "G3"],
    ["A3", "E3", "C4", "A3", "E3", "C4", "E4", "A3"],
    ["F3", "C4", "A3", "F3", "C4", "A3", "F3", "C4"],
    ["E3", "B3", "G3", "F3", "E3", "B3", "E4", "B3"],
    ["B3", "F#3", "D#4", "B3", "F#3", "D#4", "F#4", "B3"],
    ["E3", "B3", "G3", "E3", "B3", "G3", "E4", "B3"],
    ["C3", "G3", "E4", "C3", "G3", "E4", "G4", "C4"],
    ["A3", "E3", "C4", "A3", "E4", "C4", "A3", "E3"],
    ["Bb3", "F3", "D4", "Bb3", "F3", "D4", "Ab4", "F3"], // tritone Black-Ice chill
    ["B3", "F#3", "D#4", "A3", "B3", "F#3", "D#4", "B3"],
    ["B3", "D#4", "F#4", "A4", "B3", "D#4", "F#4", "r"], // cut clean into 42.0s
  ];
  const act2Osti: string[][] = [
    ["E3", "E3", "B3", "E3", "G3", "E3", "B3", "E3"],
    ["C3", "C3", "G3", "C3", "E3", "C3", "G3", "C3"],
    ["A3", "A3", "E3", "A3", "C4", "A3", "E3", "A3"],
    ["F3", "F3", "C3", "F3", "A3", "F3", "C3", "F3"],
    ["E3", "E3", "B3", "F3", "E3", "B3", "G3", "E3"],
    ["B2", "B2", "F#3", "B2", "D#3", "B2", "F#3", "B2"],
    ["E3", "E3", "B3", "E3", "G3", "B3", "E3", "B3"],
    ["C3", "C3", "G3", "E3", "C3", "G3", "E3", "G3"],
    ["A3", "A3", "E3", "C4", "A3", "E3", "C4", "E3"],
    ["Bb3", "Bb3", "F3", "D4", "Bb3", "F3", "D4", "F3"],
    ["B3", "B3", "F#3", "D#4", "B3", "F#3", "D#4", "F#3"],
    ["B3", "F#3", "D#4", "A3", "B3", "F#3", "D#4", "r"],
  ];

  // Cymbal punctuation on Act II launch (Bar 9) & Biome Blitz (Bar 16)
  put(hatNotes, barToBeat(9), "C4", 1.2, 0.48, "drum", { kind: "crash" });
  put(hatNotes, barToBeat(16), "C4", 1.2, 0.44, "drum", { kind: "crash" });

  for (let k = 0; k < 12; k++) {
    const b = 9 + k;
    const t0 = barToBeat(b);
    ch(b, act2Chords[k]);
    const r = act2Roots[k];
    const subP = r === "A" || r === "Bb" || r === "B" ? `${r}1` : `${r}2`;
    const celP = `${r}2`;
    const timpP = r === "Bb" ? "Bb2" : r === "B" ? "B2" : r === "A" ? "A2" : r === "C" ? "C3" : r === "F" ? "F2" : "E2";
    const drive = 0.48 + (k / 11) * 0.24;
    const isLast = k === 11;

    put(subNotes, t0, subP, isLast ? 3.4 : 3.85, drive * 0.90, "bass");
    put(celloBass, t0, celP, 1.4, drive * 0.85, "bass");
    put(celloBass, t0 + 1.5, celP, 1.4, drive * 0.78, "bass");
    if (!isLast) put(celloBass, t0 + 3.0, celP, 0.85, drive * 0.82, "bass");

    put(stringsPad, t0, act2Pads[k], isLast ? 3.35 : 3.85, 0.24 + (k / 11) * 0.14, "accomp");
    ostiBar(pizzStrings, b, act2Pizz[k], 0.5, [drive * 0.92, drive * 0.62, drive * 0.76, drive * 0.66], "accomp", 0.55);
    ostiBar(ostiStrings, b, act2Osti[k], 0.5, [drive * 0.88, drive * 0.58, drive * 0.72, drive * 0.62], "accomp", 0.78);

    // Syncopated 3-3-2 kinetic groove + crisp cross-stick clicks
    const kicks = isLast ? [0, 0.75, 1.5, 2.0, 2.75] : [0, 0.75, 1.5, 2.0, 2.75, 3.5];
    for (const h of kicks) {
      put(kickNotes, t0 + h, "C4", 0.35, drive * (h === 0 ? 1.0 : h === 2.0 ? 0.88 : 0.72), "drum");
    }
    if (k === 0 || k === 2 || k === 4 || k === 6 || k >= 7) {
      put(timpNotes, t0, timpP, 0.55, drive * 0.72, "drum");
    }
    // Crisp percussive clicks syncing to shapeshift & biome cuts
    if (isLast) {
      // Bar 20 (40.0-42.0s): Blood-Moon riser snapping off dead before 42.0s
      for (let i = 0; i < 12; i++) {
        put(snareNotes, t0 + i * 0.25, "C4", 0.16, 0.26 + i * 0.036, "drum");
      }
      put(timpNotes, t0 + 1.0, "B2", 2.35, 0.56, "drum", { kind: "roll" });
    } else {
      put(snareNotes, t0 + 1.0, "C4", 0.2, 0.24 + (k / 11) * 0.16, "drum", { kind: "cross" });
      put(snareNotes, t0 + 3.0, "C4", 0.22, 0.32 + (k / 11) * 0.18, "drum", { kind: "cross" });
      if (k === 5 || k === 6) {
        // P10 cyan parry & transition punch
        put(snareNotes, t0 + 2.5, "C4", 0.2, 0.42, "drum");
      }
      const nHats = k >= 7 ? 16 : 8;
      const hStep = 4.0 / nHats;
      for (let s = 0; s < nHats; s++) {
        put(hatNotes, t0 + s * hStep, "C4", 0.14, s % (nHats / 4) === 0 ? 0.24 : 0.12, "drum");
      }
    }
  }

  // Card accent bell at 23.0s (Bar 11 beat 2) + P10 parry accent at 30.267s (~Bar 15 beat 0.53)
  put(bellNotes, barToBeat(11) + 2.0, "E5", 1.5, 0.30, "color");
  put(bellNotes, barToBeat(15) + 0.5, "B5", 1.8, 0.34, "color");
  // Black-Ice celesta sparkle (Bar 18 = 36.0-38.0s)
  seq(celestaNotes, barToBeat(18), "color", 0.34, [
    ["Bb5", 0.5], ["F6", 0.5], ["D6", 0.5], ["Ab6", 0.5], ["G6", 0.5], ["F6", 0.5], ["D6", 0.5], ["Bb5", 0.5],
  ]);
  put(bellNotes, barToBeat(18), "Bb5", 1.8, 0.30, "color");
  // Blood-Moon choir swell rising into Zero-Light choke
  put(choirNotes, barToBeat(19), ["F#4", "B4", "D#5"], 3.8, 0.30, "color");
  put(choirNotes, barToBeat(20), ["A4", "B4", "D#5"], 3.35, 0.42, "color");

  // Driving Act II violin melody (develops Phrygian motif across shapeshifts & 4 biomes)
  seq(leadBow, barToBeat(9), "melody", 0.68, [
    // Bar 9 (Em) — Roach 360
    ["E5", 0.75, 1.0], ["G5", 0.75, 1.04], ["F#5", 0.5, 0.98], ["E5", 1.0, 0.96], ["B4", 1.0, 0.92],
    // Bar 10 (C) — Bat sonar
    ["C5", 0.75, 0.98], ["E5", 0.75, 1.02], ["G5", 0.5, 1.08], ["F5", 1.0, 1.0], ["E5", 1.0, 0.96],
    // Bar 11 (Am) — into Card 2 (23.0s)
    ["A5", 0.75, 1.08], ["G5", 0.75, 1.02], ["E5", 0.5, 0.98], ["C5", 1.0, 0.94], ["E5", 1.0, 0.98],
    // Bar 12 (F) — Mole breach
    ["F5", 0.75, 1.04], ["G5", 0.5, 1.02], ["A5", 0.75, 1.08], ["F5", 1.0, 1.0], ["E5", 1.0, 0.96],
    // Bar 13 (Em) — Rat sprint
    ["E5", 0.5, 1.0], ["F5", 0.5, 1.04], ["G5", 0.5, 1.08], ["B5", 1.0, 1.12], ["G5", 0.5, 1.02], ["E5", 1.0, 0.96],
    // Bar 14 (B7) — P10 Guard close-in
    ["F#5", 1.0, 1.02], ["D#5", 0.5, 0.98], ["F#5", 0.5, 1.04], ["B5", 1.5, 1.10], ["r", 0.5],
    // Bar 15 (Em) — P10 Cyan Parry riposte
    ["G5", 0.75, 1.08], ["F#5", 0.5, 1.04], ["E5", 0.75, 1.0], ["B4", 1.0, 0.94], ["E5", 1.0, 1.0],
    // Bar 16 (C) — Black Lake
    ["E5", 1.0, 1.02], ["G5", 0.5, 1.06], ["A5", 0.5, 1.08], ["G5", 1.0, 1.04], ["E5", 1.0, 0.98],
    // Bar 17 (Am) — Rot-Forest
    ["A5", 0.75, 1.10], ["G5", 0.5, 1.04], ["F5", 0.75, 1.02], ["E5", 1.0, 1.0], ["C5", 1.0, 0.96],
    // Bar 18 (Bb) — Black-Ice Rift
    ["Bb5", 1.0, 1.12], ["Ab5", 0.5, 1.06], ["F5", 0.5, 1.02], ["D5", 1.0, 0.98], ["F5", 1.0, 1.02],
    // Bar 19 (B7) — Blood-Moon
    ["F#5", 1.0, 1.06], ["G5", 0.5, 1.08], ["A5", 0.5, 1.10], ["B5", 1.5, 1.14], ["A5", 0.5, 1.08],
    // Bar 20 (B7) — Pre-collapse choke
    ["B5", 1.0, 1.12], ["A5", 0.5, 1.06], ["G5", 0.5, 1.04], ["F#5", 1.25, 1.06], ["r", 0.75],
  ]);

  // =========================================================================
  // ACT III — THE ZERO-LIGHT VOID (Bars 21-27, 42.000-56.000s) [kind: "breath"]
  // Dead air 42.0-44.5s, then ONLY ultra-faint sub-bass pressure pulses!
  // Zero melody, zero strings, zero drums — X-Dim foley owns the room.
  // =========================================================================
  ch(21, "Em");
  ch(25, "F/E");

  // Ultra-faint stalking sub pulses (velocity 0.14-0.22 -> >=20 dB below Act IV climax!)
  put(subNotes, barToBeat(22) + 1.0, "E1", 2.0, 0.15, "bass");
  put(subNotes, barToBeat(23) + 1.5, "E1", 2.2, 0.17, "bass");
  put(subNotes, barToBeat(24) + 2.0, "F1", 2.0, 0.18, "bass");
  put(subNotes, barToBeat(25) + 1.5, "E1", 2.5, 0.19, "bass");
  put(subNotes, barToBeat(26) + 2.0, "F1", 2.0, 0.21, "bass");
  put(subNotes, barToBeat(27) + 1.5, "E1", 1.8, 0.22, "bass");

  // Subtle swelling pickup at 55.65s (Beat 111.3, portal_spawn_frame=69) leading into 56.75s explosion!
  // Kept in pure E Phrygian (E-F-B-C, zero D#) until Bar 28's E Harmonic Minor portal burst.
  put(stringsPad, barToBeat(27) + 3.3, ["E3", "B3", "F4"], 2.15, 0.34, "accomp");
  put(choirNotes, barToBeat(27) + 3.3, ["E4", "F4", "B4"], 2.15, 0.34, "color");
  for (let i = 0; i < 6; i++) {
    put(snareNotes, barToBeat(27) + 3.3 + i * 0.33, "C4", 0.16, 0.22 + i * 0.055, "drum");
  }

  // =========================================================================
  // PORTAL ESCAPE SURGE (Bars 28-29, 56.000-60.000s, E Harmonic Minor)
  // EXACT BEAT 113.5 (56.750s, portal_frame=135) -> FULL ORCHESTRAL EXPLOSION!
  // =========================================================================
  ch(28, "Em", 1.5);
  ch(29, "C");
  ch(29, "B7", 2.0);

  // Exact Beat 113.5 (bar 28 + 1.5 beats = 56.750s) Portal Burst
  put(hatNotes, barToBeat(28) + 1.5, "C4", 1.8, 0.72, "drum", { kind: "crash" });
  put(bellNotes, barToBeat(28) + 1.5, ["E5", "B5"], 2.4, 0.46, "color");
  put(subNotes, barToBeat(28) + 1.5, "E2", 2.4, 0.70, "bass");
  put(celloBass, barToBeat(28) + 1.5, "E2", 2.4, 0.66, "bass");
  put(stringsPad, barToBeat(28) + 1.5, ["G3", "B3", "E4"], 2.4, 0.48, "accomp");
  put(choirNotes, barToBeat(28) + 1.5, ["G4", "B4", "E5"], 2.4, 0.56, "color");
  put(kickNotes, barToBeat(28) + 1.54, "C4", 0.5, 0.74, "drum");
  put(timpNotes, barToBeat(28) + 1.5, "E2", 0.9, 0.72, "drum");
  put(leadBrass, barToBeat(28) + 1.5, ["E4", "B4"], 2.2, 0.68, "melody");

  // Bar 29 (58.0-60.0s): Ascending surge straight into Act IV double-time
  put(subNotes, barToBeat(29), "C2", 1.9, 0.68, "bass");
  put(subNotes, barToBeat(29) + 2.0, "B1", 1.9, 0.72, "bass");
  put(celloBass, barToBeat(29), "C2", 1.9, 0.64, "bass");
  put(celloBass, barToBeat(29) + 2.0, "B2", 1.9, 0.68, "bass");
  put(stringsPad, barToBeat(29), ["G3", "C4", "E4"], 1.9, 0.48, "accomp");
  put(stringsPad, barToBeat(29) + 2.0, ["F#3", "B3", "D#4"], 1.9, 0.52, "accomp");
  put(choirNotes, barToBeat(29), ["C4", "E4", "G4"], 1.9, 0.48, "color");
  put(choirNotes, barToBeat(29) + 2.0, ["F#4", "B4", "D#5"], 1.9, 0.56, "color");
  ostiBar(ostiStrings, 29, ["C3", "E3", "G3", "C4", "C3", "E3", "G3", "C4", "B3", "D#3", "F#3", "B3", "B3", "D#3", "F#3", "B3"], 0.25, [0.64, 0.52, 0.58, 0.54], "accomp");
  for (let i = 0; i < 16; i++) {
    put(snareNotes, barToBeat(29) + i * 0.25, "C4", 0.16, 0.34 + i * 0.03, "drum");
    if (i % 4 === 0) put(kickNotes, barToBeat(29) + i * 0.25, "C4", 0.4, 0.68 + i * 0.01, "drum");
  }
  put(timpNotes, barToBeat(29) + 2.0, "B2", 1.85, 0.64, "drum", { kind: "roll" });
  seq(leadBow, barToBeat(28) + 1.5, "melody", 0.80, [
    ["E5", 0.5, 1.04], ["G5", 0.5, 1.08], ["B5", 1.5, 1.14],
    ["C6", 1.0, 1.12], ["B5", 0.5, 1.06], ["A5", 0.5, 1.04], ["G5", 0.5, 1.02], ["F#5", 1.0, 1.08], ["D#5", 0.5, 1.02],
  ]);

  // =========================================================================
  // ACT IV — DOUBLE-TIME BOSS MONTAGE (Bars 30-37, 60.000-76.000s, E Harm. Minor)
  // Matriarch (30-31), Rat King (32-33), Unlit Choir (34-35), Shoebill P1 (35.5-37)
  // =========================================================================
  const bossChords = ["Em", "C", "Am", "B7", "Em", "C", "Bb", "B7"];
  const bossRoots = ["E", "C", "A", "B", "E", "C", "Bb", "B"];
  const bossPads: string[][] = [
    ["G3", "B3", "E4"], ["G3", "C4", "E4"], ["A3", "C4", "E4"], ["F#3", "B3", "D#4"],
    ["G3", "B3", "E4"], ["G3", "C4", "E4"], ["Bb3", "D4", "F4"], ["F#3", "B3", "D#4"],
  ];
  const bossOsti: string[][] = [
    ["E3", "G3", "B3", "E4", "E3", "G3", "B3", "E4", "E3", "G3", "B3", "E4", "E3", "G3", "B3", "E4"],
    ["C3", "E3", "G3", "C4", "C3", "E3", "G3", "C4", "C3", "E3", "G3", "C4", "C3", "E3", "G3", "C4"],
    ["A3", "C4", "E4", "A3", "C4", "E4", "A3", "E3", "A3", "C4", "E4", "A3", "C4", "E4", "A3", "E3"],
    ["B3", "D#3", "F#3", "B3", "D#4", "B3", "F#3", "B3", "B3", "D#3", "F#3", "B3", "D#4", "B3", "F#3", "B3"],
    ["E3", "G3", "B3", "E4", "E3", "F3", "G3", "B3", "E3", "G3", "B3", "E4", "G3", "B3", "E4", "B3"],
    ["C3", "E3", "G3", "C4", "E4", "C4", "G3", "E3", "C3", "E3", "G3", "C4", "E4", "C4", "G3", "E3"],
    ["Bb3", "D3", "F3", "Bb3", "D4", "Bb3", "F3", "Bb3", "Bb3", "D3", "F3", "Bb3", "D4", "Bb3", "F3", "D3"],
    ["B3", "D#3", "F#3", "A3", "B3", "D#4", "F#4", "B3", "B3", "D#4", "F#4", "A4", "r", "r", "r", "r"], // hard choke before 76.000s!
  ];

  put(hatNotes, barToBeat(30), "C4", 2.0, 0.80, "drum", { kind: "crash" });
  put(hatNotes, barToBeat(32), "C4", 1.8, 0.72, "drum", { kind: "crash" });
  put(hatNotes, barToBeat(35) + 2.0, "C4", 1.8, 0.74, "drum", { kind: "crash" });
  put(bellNotes, barToBeat(30), "E5", 2.5, 0.48, "color");
  put(bellNotes, barToBeat(35) + 2.0, "E5", 2.5, 0.50, "color");

  for (let k = 0; k < 8; k++) {
    const b = 30 + k;
    const t0 = barToBeat(b);
    ch(b, bossChords[k]);
    const r = bossRoots[k];
    const subP = r === "A" || r === "Bb" || r === "B" ? `${r}1` : `${r}2`;
    const celP = `${r}2`;
    const timpP = r === "Bb" ? "Bb2" : r === "B" ? "B2" : r === "A" ? "A2" : r === "C" ? "C3" : "E2";
    const isPreSever = k === 7;
    const durCap = isPreSever ? 3.1 : 3.85;

    put(subNotes, t0, subP, durCap, 0.70, "bass");
    put(celloBass, t0, celP, 1.4, 0.68, "bass");
    put(celloBass, t0 + 1.5, celP, 1.3, 0.62, "bass");
    if (!isPreSever) put(celloBass, t0 + 3.0, celP, 0.85, 0.66, "bass");

    put(stringsPad, t0, bossPads[k], durCap, 0.40, "accomp");
    ostiBar(ostiStrings, b, bossOsti[k], 0.25, [0.64, 0.46, 0.54, 0.48], "accomp", 0.76);
    put(choirNotes, t0, bossPads[k], durCap, 0.42 + (k >= 5 ? 0.08 : 0), "color");

    // Double-time 240 BPM war percussion feel
    const kickHits = isPreSever ? [0, 0.5, 1.0, 1.5, 2.0, 2.5] : [0, 0.5, 1.0, 1.5, 2.0, 2.5, 3.0, 3.5];
    for (const h of kickHits) {
      const kv = h % 2 === 0 ? 0.74 : 0.58;
      put(kickNotes, t0 + h, "C4", 0.35, kv, "drum");
    }
    const timpHits = isPreSever ? [0, 1.5, 2.5] : [0, 1.5, 2.5, 3.5];
    for (const h of timpHits) {
      put(timpNotes, t0 + h, timpP, 0.45, 0.64, "drum");
    }
    const snHits = isPreSever ? [0.75, 1.75, 2.75] : [0.75, 1.75, 2.75, 3.25, 3.75];
    for (const h of snHits) {
      put(snareNotes, t0 + h, "C4", 0.18, 0.58, "drum");
    }
    const hMax = isPreSever ? 12 : 16;
    for (let s = 0; s < hMax; s++) {
      put(hatNotes, t0 + s * 0.25, "C4", 0.12, s % 4 === 0 ? 0.30 : 0.16, "drum");
    }
  }

  // Boss brass anthem melody (saves B5 peak strictly for Phase 2 Climax at 78.500s!)
  seq(leadBrass, barToBeat(30), "melody", 0.74, [
    // Bar 30 (Em) — Matriarch
    ["E4", 1.5, 0.94], ["G4", 0.5, 0.94], ["F#4", 0.5, 0.92], ["E4", 1.0, 0.92], ["B4", 0.5, 0.98],
    // Bar 31 (C) — dramatic falling fourths (distinct from any stepwise reference)
    ["C5", 1.5, 0.98], ["G4", 0.5, 0.94], ["E4", 1.0, 0.92], ["B4", 1.0, 0.94],
    // Bar 32 (Am) — Rat King jagged leap motif
    ["A4", 1.0, 0.98], ["E5", 1.0, 1.04], ["C5", 0.5, 0.96], ["A4", 1.0, 0.94], ["F#5", 0.5, 1.02],
    // Bar 33 (B7)
    ["D#5", 1.5, 1.02], ["E5", 0.5, 1.04], ["F#5", 1.0, 1.06], ["D#5", 1.0, 1.00],
    // Bar 34 (Em) — Unlit Choir flash + cyan parry
    ["E5", 1.5, 1.04], ["G5", 0.5, 1.06], ["F#5", 0.5, 1.02], ["E5", 1.0, 1.00], ["B4", 0.5, 0.96],
    // Bar 35 (C) — into Shoebill P1
    ["C5", 1.0, 1.02], ["E5", 0.5, 1.04], ["G5", 1.5, 1.08], ["F#5", 1.0, 1.02],
    // Bar 36 (Bb) — Shoebill tritone dread
    ["Bb4", 1.0, 1.00], ["D5", 1.0, 1.04], ["F5", 1.0, 1.08], ["E5", 1.0, 1.04],
    // Bar 37 (B7) — choke straight into Wing-Sever mute at Beat 152.0 (76.000s)!
    ["F#5", 1.0, 1.06], ["G5", 0.5, 1.08], ["A5", 1.25, 1.12], ["r", 1.25],
  ]);

  // =========================================================================
  // WING-SEVER HITSTOP MUTE (76.000-78.500s, Beats 152-157) [kind: "breath"]
  // ZERO notes! Dead silence for solitary metallic-bone crack + sub-drop!
  // =========================================================================

  // =========================================================================
  // PEAK CLIMAX — PHASE 2 BROKEN-WING LUNGE (78.500-84.000s, Beats 157-168)
  // ABSOLUTE LOUDEST MOMENT OF THE TRAILER (brass B5 peak!)
  // =========================================================================
  ch(39, "Em", 1.0);
  ch(40, "C");
  ch(41, "B7");

  // 78.500s (bar 39 + 1.0 = beat 157.0)
  const p2Start = barToBeat(39) + 1.0;
  put(hatNotes, p2Start, "C4", 2.2, 1.0, "drum", { kind: "crash" });
  put(hatNotes, barToBeat(40), "C4", 1.8, 0.85, "drum", { kind: "crash" });
  put(hatNotes, barToBeat(41), "C4", 1.8, 0.90, "drum", { kind: "crash" });
  put(bellNotes, p2Start, ["E5", "B5"], 3.0, 0.72, "color");
  put(pianoNotes, p2Start, ["E2", "B2", "E3", "G3", "B3"], 1.5, 0.92, "accomp", { roll: 0.015 });

  // Beat 157..160 (Em peak)
  put(subNotes, p2Start, "E2", 2.9, 1.0, "bass");
  put(celloBass, p2Start, "E2", 2.9, 0.98, "bass");
  put(stringsPad, p2Start, ["E3", "B3", "E4", "G4"], 2.9, 0.76, "accomp");
  put(choirNotes, p2Start, ["G4", "B4", "E5"], 2.9, 0.96, "color");
  for (let i = 0; i < 12; i++) {
    put(ostiStrings, p2Start + i * 0.25, ["E3", "G3", "B3", "E4"][i % 4], 0.19, 0.86, "accomp");
    if (i % 2 === 0) put(kickNotes, p2Start + i * 0.25 + (i === 0 ? 0.03 : 0), "C4", 0.38, i === 0 ? 1.0 : 0.88, "drum");
    if (i % 4 === 2) put(snareNotes, p2Start + i * 0.25, "C4", 0.22, 0.84, "drum");
    put(hatNotes, p2Start + i * 0.25, "C4", 0.12, 0.38, "drum");
  }
  put(timpNotes, p2Start, "E2", 0.8, 1.0, "drum");
  put(timpNotes, p2Start + 1.5, "E2", 0.7, 0.92, "drum");

  // Bar 40 (C) + Bar 41 (B7 -> smash cut 84.000s!) — slightly below p2Start so 78.5s owns the ARC peak
  for (const spec of [
    { b: 40, sub: "C2", cel: "C2", pad: ["C3", "G3", "C4", "E4"], cho: ["E4", "G4", "C5"], timp: "C3", maxS: 16, peak: 0.80 },
    { b: 41, sub: "B1", cel: "B2", pad: ["B2", "F#3", "B3", "D#4"], cho: ["F#4", "B4", "D#5"], timp: "B2", maxS: 15, peak: 0.84 },
  ]) {
    const t0 = barToBeat(spec.b);
    const dur = spec.maxS * 0.25;
    put(subNotes, t0, spec.sub, dur, spec.peak, "bass");
    put(celloBass, t0, spec.cel, dur, spec.peak * 0.94, "bass");
    put(stringsPad, t0, spec.pad, dur, spec.peak * 0.72, "accomp");
    put(choirNotes, t0, spec.cho, dur, spec.peak * 0.90, "color");
    for (let i = 0; i < spec.maxS; i++) {
      put(ostiStrings, t0 + i * 0.25, spec.pad[i % 4], 0.19, spec.peak * 0.82, "accomp");
      if (i % 2 === 0) put(kickNotes, t0 + i * 0.25, "C4", 0.35, spec.peak * (i % 4 === 0 ? 0.96 : 0.80), "drum");
      if (i % 4 === 2 || (spec.b === 41 && i >= 10)) put(snareNotes, t0 + i * 0.25, "C4", 0.18, spec.peak * 0.82, "drum");
      put(hatNotes, t0 + i * 0.25, "C4", 0.12, spec.peak * 0.36, "drum");
    }
    put(timpNotes, t0, spec.timp, 0.7, spec.peak * 0.92, "drum");
    put(timpNotes, t0 + 2.0, spec.timp, 0.7, spec.peak * 0.88, "drum");
  }

  // Blazing peak brass melody — B5 peak reserved strictly for Phase 2 Climax!
  seq(leadBrass, p2Start, "melody", 1.0, [
    ["G5", 0.5, 1.0], ["B5", 1.5, 1.0], ["A5", 0.5, 0.96], ["G5", 0.5, 0.94],
    ["C6", 1.5, 0.96], ["B5", 0.5, 0.94], ["A5", 1.0, 0.90], ["G5", 1.0, 0.88],
    ["F#5", 1.0, 0.94], ["A5", 1.0, 0.96], ["B5", 1.5, 1.0], ["r", 0.5],
  ]);

  // =========================================================================
  // TITLE SLAM — "THE LOST HUSK" (Bars 42-45, 84.000-92.000s, Emadd9 -> decay)
  // Massive low brass + cathedral bell + piano + choir fading cleanly by 90.5s
  // =========================================================================
  ch(42, "Emadd9");
  ch(44, "Em");

  const tTitle = barToBeat(42);
  // Resonant arrival strike (intentionally staggered & leaner than 78.5s Phase 2 climax so ARC peaks at payoff!)
  put(subNotes, tTitle, "E2", 10.5, 0.46, "bass");
  put(celloBass, tTitle, "E2", 10.0, 0.38, "bass");
  put(leadBrass, tTitle + 0.02, ["E3", "B3", "E4"], 5.2, 0.42, "melody", { roll: 0.04 });
  put(pianoNotes, tTitle, ["E2", "B2", "F#3", "G3", "B3", "E4"], 5.0, 0.50, "accomp", { roll: 0.045 });
  put(stringsPad, tTitle, ["E3", "B3", "F#4", "G4"], 9.5, 0.32, "accomp");
  put(choirNotes, tTitle, ["B3", "E4", "G4"], 9.0, 0.32, "color");
  put(bellNotes, tTitle + 0.04, ["E5", "B5"], 5.0, 0.46, "color");
  put(kickNotes, tTitle + 0.08, "C4", 1.1, 0.44, "drum");
  put(timpNotes, tTitle + 0.03, "E2", 3.0, 0.48, "drum");
  put(hatNotes, tTitle, "C4", 2.5, 0.32, "drum", { kind: "crash" });

  // Shimmering descending harp echo across title hold
  seq(harpNotes, tTitle + 0.5, "color", 0.30, [
    ["B5", 0.5, 1.0], ["G5", 0.5, 0.9], ["F#5", 0.5, 0.85], ["E5", 0.5, 0.8],
    ["B4", 0.5, 0.72], ["G4", 0.5, 0.65], ["F#4", 0.5, 0.58], ["E4", 1.0, 0.5], ["r", 3.0],
    ["B4", 0.5, 0.42], ["E5", 0.5, 0.38], ["r", 3.0],
  ]);

  // =========================================================================
  // WHISPER-THIN DREAD CODA (Bars 46-47, 92.000-96.000s) [kind: "breath"]
  // Lone eerie glass harmonic dying cleanly by 94.2s before Grief Lantern snap
  // =========================================================================
  ch(46, "Em");
  put(leadBow, barToBeat(46), "E5", 3.2, 0.16, "melody");
  put(celestaNotes, barToBeat(46) + 1.0, "F5", 1.2, 0.14, "color");
  put(celestaNotes, barToBeat(46) + 2.5, "E5", 1.2, 0.11, "color");

  // Plan sections: constant dyn prevents auto-caesura time drift so every beat locks to 0.500s!
  const sections: Section[] = [
    { id: "act1_dread", bars: 9, mood: "tension", key: "E", mode: "phrygian", melody: ["drone", "stepwise"], dyn: [0.74, 0.74], ending: "tail" },
    { id: "act2_kinetic", bars: 12, mood: "tension", key: "E", mode: "aeolian", melody: ["ostinato", "hook"], dyn: [0.74, 0.74], ending: "tail" },
    { id: "act3_void", bars: 7, mood: "tension", key: "E", mode: "phrygian", melody: ["drone"], dyn: [0.74, 0.74], ending: "tail" },
    { id: "act3_portal_surge", bars: 2, mood: "tension", key: "E", mode: "harmonicMinor", melody: ["hook"], dyn: [0.74, 0.74], ending: "tail" },
    { id: "act4_boss_montage", bars: 8, mood: "tension", key: "E", mode: "harmonicMinor", melody: ["ostinato", "hook"], dyn: [0.74, 0.74], ending: "tail" },
    { id: "act4_sever_mute", bars: 1, mood: "tension", key: "E", mode: "harmonicMinor", melody: ["drone"], dyn: [0.74, 0.74], ending: "tail" },
    { id: "act4_climax_p2", bars: 3, mood: "tension", key: "E", mode: "harmonicMinor", melody: ["hook", "ostinato"], dyn: [0.74, 0.74], ending: "tail" },
    { id: "act4_title_coda", bars: 6, mood: "tension", key: "E", mode: "aeolian", melody: ["drone", "themeTransformation"], dyn: [0.74, 0.74], ending: "tail" },
  ];

  const parts: Part[] = [
    {
      id: "leadBow",
      inst: "bowedSolo",
      role: "melody",
      notes: leadBow,
      gainDb: 6.5,
      pan: -0.04,
      send: 0.20,
      opts: { attack: 0.075, vibrato: 15, pressure: 0.58 },
    },
    {
      id: "leadBrass",
      inst: "brass",
      role: "melody",
      notes: leadBrass,
      gainDb: 6.0,
      pan: 0.04,
      send: 0.18,
      opts: { attack: 0.05, bright: 1.04, players: 4, width: 0.45 },
    },
    {
      id: "stringsPad",
      inst: "strings",
      role: "accomp",
      notes: stringsPad,
      gainDb: -7.5,
      send: 0.20,
      opts: { attack: 0.45, release: 0.9, bright: 0.58, width: 0.82 },
    },
    {
      id: "ostiStrings",
      inst: "strings",
      role: "accomp",
      notes: ostiStrings,
      gainDb: -8.0,
      send: 0.10,
      opts: { attack: 0.012, release: 0.08, bright: 0.74, width: 0.62 },
    },
    {
      id: "pizzStrings",
      inst: "strings",
      role: "accomp",
      notes: pizzStrings,
      gainDb: -6.5,
      pan: 0.12,
      send: 0.10,
      opts: { pizz: true, bright: 0.80, width: 0.55 },
    },
    {
      id: "celloBass",
      inst: "strings",
      role: "bass",
      notes: celloBass,
      gainDb: -2.5,
      send: 0.08,
      opts: { attack: 0.16, release: 0.75, bass: true, bright: 0.52 },
    },
    {
      id: "sub",
      inst: "sub",
      role: "bass",
      notes: subNotes,
      gainDb: -6.0,
      send: 0.0,
      opts: { cut: 112 },
    },
    {
      id: "choir",
      inst: "choir",
      role: "color",
      notes: choirNotes,
      gainDb: -14.0,
      send: 0.20,
      opts: { vowel: "uoa", attack: 0.35, release: 0.85, width: 0.82 },
    },
    {
      id: "piano",
      inst: "piano",
      role: "accomp",
      notes: pianoNotes,
      gainDb: -2.5,
      send: 0.16,
    },
    {
      id: "harp",
      inst: "harp",
      role: "color",
      notes: harpNotes,
      gainDb: -2.5,
      send: 0.18,
    },
    {
      id: "celesta",
      inst: "celesta",
      role: "color",
      notes: celestaNotes,
      gainDb: -4.0,
      send: 0.20,
    },
    {
      id: "bell",
      inst: "fmBell",
      role: "color",
      notes: bellNotes,
      gainDb: -3.5,
      send: 0.20,
      opts: { ratio: 2.38, width: 0.55 },
    },
    {
      id: "kick",
      inst: "kick",
      role: "drum",
      notes: kickNotes,
      gainDb: -5.5,
      send: 0.08,
      opts: { soft: 0.85 },
    },
    {
      id: "snare",
      inst: "snare",
      role: "drum",
      notes: snareNotes,
      gainDb: -5.5,
      send: 0.12,
    },
    {
      id: "timpani",
      inst: "timpani",
      role: "drum",
      notes: timpNotes,
      gainDb: -7.5,
      send: 0.12,
      opts: { decay: 1.35 },
    },
    {
      id: "hat",
      inst: "hat",
      role: "drum",
      notes: hatNotes,
      gainDb: -4.5,
      send: 0.10,
    },
  ];

  // Declare authored silence/void spans as kind: "breath" for ghostCheck / reverbCheck
  const arrangement = [
    { id: "act1_cold_wake", kind: "intro", from: 0, bars: 9 },
    { id: "act2_kinetic_drive", kind: "groove", from: 9, bars: 12 },
    { id: "act3_zero_light_void", kind: "breath", from: 21, bars: 7 },
    { id: "act3_portal_surge", kind: "build", from: 28, bars: 2 },
    { id: "act4_boss_montage", kind: "drop", from: 30, bars: 8 },
    { id: "act4_wing_sever_mute", kind: "breath", from: 38, bars: 1 },
    { id: "act4_climax_p2", kind: "drop", from: 39, bars: 3 },
    { id: "act4_title_slam", kind: "swell", from: 42, bars: 4 },
    { id: "act4_dread_coda", kind: "breath", from: 46, bars: 2 },
  ];

  const sumBars = sections.reduce((acc, s) => acc + s.bars, 0);
  if (sumBars !== TOTAL_BARS) {
    throw new Error(`trailerScoreV2 bar mismatch: got ${sumBars}, expected ${TOTAL_BARS}`);
  }

  return {
    title: "The Lost Husk (Official Reveal Trailer v2 Score)",
    seed: 77702,
    tail: 2.0,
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
