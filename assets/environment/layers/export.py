"""Batch-export all visible layers of a Krita document as full-canvas RGBA PNGs.

Each visible drawable layer is saved directly into the target directory using
full document bounds so Parallax2D layers stay aligned in Godot 4.7.

Usage (Krita Tools -> Scripts -> Scripter):
    Open a .kra document in Krita, load or paste this script in Scripter, and
    click Run. Exports visible layers of ``Krita.instance().activeDocument()``
    into the directory containing ``export.py`` (or the current working
    directory when ``__file__`` is unset in an unsaved Scripter buffer).

Usage (Headless CLI via kritarunner):
    APPDIR=/home/dharmishthantal/.local/opt/krita-5.3.4.1 \\
    LD_LIBRARY_PATH=/home/dharmishthantal/.local/opt/krita-5.3.4.1/usr/lib:/home/dharmishthantal/.local/opt/krita-5.3.4.1/usr/lib64 \\
    QT_PLUGIN_PATH=/home/dharmishthantal/.local/opt/krita-5.3.4.1/usr/plugins \\
    PYTHONPATH=/home/dharmishthantal/the-lost-husk/assets/environment/layers \\
    /home/dharmishthantal/.local/opt/krita-5.3.4.1/usr/bin/kritarunner \\
        -s export -- /path/to/scene.kra [output_dir]

    (Or invoke via the AppImage/AppRun wrapper with ``kritarunner -s export -- <doc.kra> [output_dir]``
    from ``assets/environment/layers/``.)
"""

from __future__ import annotations

import re
import sys
from pathlib import Path

from krita import InfoObject, Krita

try:
    from PyQt5.QtCore import QRect
except ImportError:
    from PyQt6.QtCore import QRect

_INVALID_FILENAME_CHARS_RE = re.compile(r'[<>:"/\\|?*\x00-\x1f]')


def _default_output_dir() -> Path:
    """Resolve the default export directory, falling back to CWD in Scripter."""
    if "__file__" in globals():
        return Path(__file__).resolve().parent
    return Path.cwd()


def _sanitize_stem(layer_name: str) -> str:
    """Convert a Krita layer name into a safe, clean filename stem."""
    cleaned = _INVALID_FILENAME_CHARS_RE.sub("_", layer_name).strip(" .")
    if cleaned.lower().endswith(".png"):
        cleaned = cleaned[:-4].strip(" .")
    return cleaned or "layer"


def _unique_png_path(output_dir: Path, raw_name: str, used_stems: set[str]) -> Path:
    """Return a unique ``.png`` path in ``output_dir``, suffixing collisions with _1, _2."""
    base_stem = _sanitize_stem(raw_name)
    candidate = base_stem
    suffix_index = 1
    while candidate.lower() in used_stems:
        candidate = f"{base_stem}_{suffix_index}"
        suffix_index += 1
    used_stems.add(candidate.lower())
    return output_dir / f"{candidate}.png"


def _build_png_export_config() -> InfoObject:
    """Build lossless RGBA PNG export settings for Krita's Node.save."""
    config = InfoObject()
    config.setProperty("alpha", True)
    config.setProperty("compression", 6)
    config.setProperty("indexed", False)
    config.setProperty("interlaced", False)
    config.setProperty("forceSRGB", False)
    config.setProperty("saveSRGBProfile", False)
    config.setProperty("transparencyFillcolor", [0, 0, 0])
    return config


def _collect_visible_drawable_nodes(parent_node) -> list:
    """Walk childNodes recursively, skipping hidden subtrees, filters, and masks."""
    nodes = []
    for node in parent_node.childNodes():
        if not node.visible():
            continue

        node_type = (node.type() or "").lower()
        if node_type == "grouplayer":
            nodes.extend(_collect_visible_drawable_nodes(node))
            continue

        if "filter" in node_type or "mask" in node_type:
            continue

        nodes.append(node)
    return nodes


def export_document_layers(document, output_dir: Path | None = None) -> list[Path]:
    """Export all visible drawable layers of ``document`` as aligned RGBA PNGs."""
    target_dir = (
        Path(output_dir).expanduser().resolve()
        if output_dir is not None
        else _default_output_dir()
    )
    target_dir.mkdir(parents=True, exist_ok=True)

    app = Krita.instance()
    prev_batchmode = app.batchmode()
    exported_paths: list[Path] = []

    try:
        app.setBatchmode(True)
        res = document.resolution() / 72.0
        bounds = QRect(0, 0, document.width(), document.height())
        config = _build_png_export_config()
        used_stems: set[str] = set()

        for node in _collect_visible_drawable_nodes(document.rootNode()):
            out_path = _unique_png_path(target_dir, node.name(), used_stems)
            if not node.save(str(out_path), res, res, config, bounds):
                raise RuntimeError(
                    f"Failed to export layer '{node.name()}' to '{out_path}'."
                )
            exported_paths.append(out_path)
    finally:
        app.setBatchmode(prev_batchmode)

    return exported_paths


def export_active_document(output_dir: Path | None = None) -> list[Path]:
    """Export visible layers from the currently active Krita document (Scripter)."""
    app = Krita.instance()
    document = app.activeDocument()
    if document is None:
        print("No active Krita document to export.", file=sys.stderr)
        return []

    exported_paths = export_document_layers(document, output_dir=output_dir)
    for path in exported_paths:
        print(path)
    return exported_paths


def __main__(args: list[str]) -> None:
    """Headless entry point invoked by ``kritarunner -s export -- <doc.kra> [output_dir]``."""
    if not args:
        print(
            "Usage: kritarunner -s export -- <doc.kra> [output_dir]",
            file=sys.stderr,
        )
        sys.exit(1)

    doc_path = Path(args[0]).expanduser().resolve()
    if not doc_path.is_file():
        print(f"Krita document not found: {doc_path}", file=sys.stderr)
        sys.exit(1)

    output_dir = Path(args[1]).expanduser().resolve() if len(args) > 1 else None

    app = Krita.instance()
    document = app.openDocument(str(doc_path))
    if document is None:
        print(f"Failed to open Krita document: {doc_path}", file=sys.stderr)
        sys.exit(1)

    try:
        exported_paths = export_document_layers(document, output_dir=output_dir)
    finally:
        document.close()

    for path in exported_paths:
        print(path)


if __name__ == "__main__":
    export_active_document()
