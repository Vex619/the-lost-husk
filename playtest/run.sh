#!/usr/bin/env bash
set -euo pipefail

if [ "$#" -lt 1 ]; then
	echo "Usage: playtest/run.sh <inputs> [--room=R1 --light=80 --hearts=5 --abilities=... --corpses=...]" >&2
	exit 2
fi

INPUT_ARG="$1"
shift

if [ -f "$INPUT_ARG" ]; then
	INPUT_ABS="$(cd "$(dirname "$INPUT_ARG")" && pwd)/$(basename "$INPUT_ARG")"
else
	SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
	PROJECT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
	if [ -f "$PROJECT_DIR/$INPUT_ARG" ]; then
		INPUT_ABS="$PROJECT_DIR/$INPUT_ARG"
	else
		echo "ERR: input file not found: $INPUT_ARG" >&2
		exit 2
	fi
fi

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
PROJECT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
BIN_DIR="$PROJECT_DIR/playtest/.bin"
GODOT_VER="4.7.1-stable"
GODOT_ZIP="Godot_v${GODOT_VER}_linux.x86_64.zip"
GODOT_EXE_NAME="Godot_v${GODOT_VER}_linux.x86_64"
GODOT_URL="https://github.com/godotengine/godot/releases/download/${GODOT_VER}/${GODOT_ZIP}"

# 1. Install Ubuntu graphics/Xvfb dependencies if missing.
if command -v apt-get >/dev/null 2>&1; then
	MISSING_PKGS=()
	dpkg -s mesa-vulkan-drivers >/dev/null 2>&1 || MISSING_PKGS+=(mesa-vulkan-drivers)
	command -v xvfb-run >/dev/null 2>&1 || MISSING_PKGS+=(xvfb)
	command -v curl >/dev/null 2>&1 || MISSING_PKGS+=(curl)
	command -v unzip >/dev/null 2>&1 || MISSING_PKGS+=(unzip)
	if [ "${#MISSING_PKGS[@]}" -gt 0 ]; then
		SUDO=""
		if [ "$(id -u)" -ne 0 ] && command -v sudo >/dev/null 2>&1; then
			SUDO="sudo"
		fi
		$SUDO apt-get update -qq >&2
		$SUDO env DEBIAN_FRONTEND=noninteractive apt-get install -y -qq "${MISSING_PKGS[@]}" >&2
	fi
fi

# 2. Resolve or download Godot 4.7.1 Linux x86_64.
GODOT_BIN="${GODOT_BIN:-}"
if [ -z "$GODOT_BIN" ] || [ ! -x "$GODOT_BIN" ]; then
	if [ -x "$BIN_DIR/$GODOT_EXE_NAME" ]; then
		GODOT_BIN="$BIN_DIR/$GODOT_EXE_NAME"
	elif command -v godot >/dev/null 2>&1 && godot --version 2>/dev/null | grep -q '^4\.7\.1'; then
		GODOT_BIN="$(command -v godot)"
	else
		mkdir -p "$BIN_DIR"
		TMP_ZIP="$BIN_DIR/$GODOT_ZIP"
		echo "Downloading Godot ${GODOT_VER}..." >&2
		curl -fsSL "$GODOT_URL" -o "$TMP_ZIP"
		if command -v unzip >/dev/null 2>&1; then
			unzip -q -o "$TMP_ZIP" -d "$BIN_DIR"
		else
			python3 -m zipfile -e "$TMP_ZIP" "$BIN_DIR"
		fi
		rm -f "$TMP_ZIP"
		chmod +x "$BIN_DIR/$GODOT_EXE_NAME"
		GODOT_BIN="$BIN_DIR/$GODOT_EXE_NAME"
	fi
fi

# 3. Force Mesa llvmpipe software Vulkan when no GPU render node is present (or PLAYTEST_SWRAST=1).
if [ -z "${VK_ICD_FILENAMES:-}" ] && [ -z "${VK_DRIVER_FILES:-}" ]; then
	if [ "${PLAYTEST_SWRAST:-0}" = "1" ] || [ ! -e /dev/dri/renderD128 ]; then
		for icd in /usr/share/vulkan/icd.d/lvp_icd.x86_64.json /usr/share/vulkan/icd.d/lvp_icd.*.json; do
			if [ -f "$icd" ]; then
				export VK_ICD_FILENAMES="$icd"
				export VK_DRIVER_FILES="$icd"
				break
			fi
		done
	fi
fi

# 4. First-run project import.
if [ ! -f "$PROJECT_DIR/.godot/global_script_class_cache.cfg" ] || [ ! -d "$PROJECT_DIR/.godot/imported" ]; then
	"$GODOT_BIN" --headless --path "$PROJECT_DIR" --import --quit >/dev/null 2>&1 || true
fi

# 5. Launch deterministic 60 FPS playtest under xvfb-run and filter output.
GODOT_ARGS=(
	--path "$PROJECT_DIR"
	--fixed-fps 60
	--disable-vsync
	--audio-driver Dummy
	--
	"--playtest=$INPUT_ABS"
	"$@"
)

if command -v xvfb-run >/dev/null 2>&1; then
	CMD=(env -u WAYLAND_DISPLAY xvfb-run -a -s "-screen 0 1280x720x24" "$GODOT_BIN" "${GODOT_ARGS[@]}")
elif [ -n "${DISPLAY:-}" ] || [ -n "${WAYLAND_DISPLAY:-}" ]; then
	CMD=("$GODOT_BIN" "${GODOT_ARGS[@]}")
else
	CMD=("$GODOT_BIN" --headless "${GODOT_ARGS[@]}")
fi

set +e
"${CMD[@]}" 2>&1 | awk '
BEGIN { err_count = 0 }
/^\[PT\] / {
	sub(/^\[PT\] /, "")
	print
	fflush()
	next
}
/^(ERROR:|SCRIPT ERROR:|USER ERROR:|SHADER ERROR:|Parse Error:|Compile Error:)/ {
	if (!seen[$0] && err_count < 10) {
		seen[$0] = 1
		err_count++
		print "ERR: " $0
		fflush()
	}
}
'
RC="${PIPESTATUS[0]}"
set -e
exit "$RC"
