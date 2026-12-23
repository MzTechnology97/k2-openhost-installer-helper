#!/usr/bin/env bash
# shaketune: upstream's installer ends by restarting Klipper, which fails on a
# host without the K2 connected. That alone is not an error; a failure before
# the module is linked is.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
fail_test() { echo "FAIL: $*" >&2; exit 1; }

export HOME="$TMP/home" HELPER_DIR="$ROOT" KLIPPER_DIR="$TMP/klipper" KLIPPY_ENV="$TMP/env"
export PRINTER_DATA="$TMP/home/printer_data" SHAKETUNE_DIR="$TMP/shaketune" K2OH_EXTRAS_LIB_ONLY=1
mkdir -p "$PRINTER_DATA/config" "$KLIPPER_DIR/klippy/extras" "$KLIPPY_ENV/bin" "$SHAKETUNE_DIR/shaketune"
printf '[include macros/overrides.cfg]\n' > "$PRINTER_DATA/config/printer.cfg"
touch "$PRINTER_DATA/config/moonraker.conf" "$SHAKETUNE_DIR/requirements.txt"
printf '#!/bin/sh\nexit 0\n' > "$KLIPPY_ENV/bin/pip"; chmod +x "$KLIPPY_ENV/bin/pip"

# shellcheck source=/dev/null
source "$ROOT/scripts/extras.sh"
clone_or_update() { :; }
restart_service() { :; }
klipper_is_printing() { return 1; }

# 1. The installer stops before linking the module.
printf 'exit 1\n' > "$SHAKETUNE_DIR/install.sh"
if (shaketune) >/dev/null 2>&1; then fail_test "a failed installer was accepted"; fi
is_installed shaketune && fail_test "marked as installed after a failure"

# 2. Everything done, only the Klipper restart fails.
cat > "$SHAKETUNE_DIR/install.sh" <<IN
ln -sfn "$SHAKETUNE_DIR/shaketune" "$KLIPPER_DIR/klippy/extras/shaketune"
printf '\n[update_manager Klippain-ShakeTune]\ntype: git_repo\n' >> "$PRINTER_DATA/config/moonraker.conf"
exit 1
IN
out="$(shaketune 2>&1)" || fail_test "a failed Klipper restart stopped the install: $out"
grep -q '^\[include shaketune.cfg\]' "$PRINTER_DATA/config/printer.cfg" || fail_test "shaketune.cfg not included"
is_installed shaketune || fail_test "not marked as installed"

# 3. Never during a print.
klipper_is_printing() { return 0; }
if (shaketune) >/dev/null 2>&1; then fail_test "accepted during a print"; fi
echo "shaketune tests passed"
