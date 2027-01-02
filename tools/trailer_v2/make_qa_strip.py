#!/usr/bin/env python3
"""Generate a labeled 3x2 (1920x720) visual QA contact strip PNG for a captured clip."""
import json
import pathlib
import subprocess
import sys
import tempfile

FONT_PATH = "/home/dharmishthantal/.local/share/fonts/JetBrainsMonoNerd/JetBrainsMonoNerdFontMono-Regular.ttf"


def pick_hero_frame(tel: dict, keep: int) -> tuple[int, str]:
    for key, tag in [
        ("wing_sever_frame", "WING_SEVER"),
        ("portal_frame", "PORTAL"),
        ("xdim_flip_frame", "XDIM_FLIP"),
    ]:
        val = tel.get(key)
        if val is not None:
            return max(0, min(keep - 1, int(val))), tag
    parries = tel.get("parry_frames") or []
    if parries:
        return max(0, min(keep - 1, int(parries[0]))), "PARRY"
    hitstops = tel.get("hitstop_frames") or []
    if hitstops:
        return max(0, min(keep - 1, int(hitstops[0]))), "HITSTOP"
    portal_sp = tel.get("portal_spawn_frame")
    if portal_sp is not None:
        return max(0, min(keep - 1, int(portal_sp))), "PORTAL_SPAWN"
    return max(0, min(keep - 1, int(round(keep * 0.60)))), "HERO_60%"


def main() -> int:
    if len(sys.argv) != 4:
        print("Usage: make_qa_strip.py <clip.mkv> <telemetry.json> <out.png>", file=sys.stderr)
        return 2
    mkv = pathlib.Path(sys.argv[1])
    tel_path = pathlib.Path(sys.argv[2])
    out_png = pathlib.Path(sys.argv[3])
    out_png.parent.mkdir(parents=True, exist_ok=True)

    tel = json.loads(tel_path.read_text())
    keep = int(tel["keep_frames"])
    hero_f, hero_tag = pick_hero_frame(tel, keep)
    picks = [
        (0, "0%"),
        (int(round((keep - 1) * 0.25)), "25%"),
        (int(round((keep - 1) * 0.50)), "50%"),
        (int(round((keep - 1) * 0.75)), "75%"),
        (int(round((keep - 1) * 0.95)), "95%"),
        (hero_f, hero_tag),
    ]

    with tempfile.TemporaryDirectory(prefix="tlh_qa_") as td:
        tmp = pathlib.Path(td)
        tiles = []
        for idx, (fnum, tag) in enumerate(picks):
            tile_path = tmp / f"tile_{idx}.png"
            t_sec = fnum / 60.0
            label = f"{tel['clip']} | f={fnum}/{keep-1} ({t_sec:.2f}s) | {tag}"
            esc_label = label.replace("\\", "\\\\").replace(":", "\\:").replace("'", "\\'")
            vf = (
                f"select='eq(n\\,{fnum})',scale=640:360:flags=area,"
                f"drawbox=x=0:y=0:w=640:h=26:color=black@0.72:t=fill,"
                f"drawtext=fontfile={FONT_PATH}:expansion=none:text='{esc_label}':"
                f"x=8:y=6:fontsize=14:fontcolor=white"
            )
            cmd = [
                "ffmpeg", "-hide_banner", "-loglevel", "error", "-y",
                "-i", str(mkv),
                "-vf", vf,
                "-frames:v", "1",
                str(tile_path),
            ]
            subprocess.run(cmd, check=True)
            tiles.append(tile_path)

        # Combine 3x2 grid (1920x720)
        inputs = []
        for t in tiles:
            inputs.extend(["-i", str(t)])
        fc = (
            "[0:v][1:v][2:v]hstack=inputs=3[top];"
            "[3:v][4:v][5:v]hstack=inputs=3[bot];"
            "[top][bot]vstack=inputs=2[out]"
        )
        subprocess.run(
            [
                "ffmpeg", "-hide_banner", "-loglevel", "error", "-y",
                *inputs,
                "-filter_complex", fc,
                "-map", "[out]",
                "-frames:v", "1",
                str(out_png),
            ],
            check=True,
        )
    print(f"QA_STRIP_OK clip={tel['clip']} out={out_png} hero=f{hero_f}({hero_tag})")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
