#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
export HOME="$TMP/home" HELPER_DIR="$ROOT" K2OH_T113_LIB_ONLY=1 K2OH_KALICO_FW_DIR="$TMP/fw"
mkdir -p "$HOME" "$TMP/fw/out"
# shellcheck source=/dev/null
source "$ROOT/scripts/t113.sh"

fail_test() { echo "FAIL: $*" >&2; exit 1; }

# Set name from the two built files
[[ "$(kalico_set_name mcu0_120_G32-kal0_29b_3dc.bin noz0_130_G30-kal0_2bb_d23.bin)" == "kalico-29b3dc-2bbd23" ]] \
    || fail_test "set name"
( kalico_set_name mcu0_120_G32-mcu0_001_000.bin noz0_130_G30-kal0_2bb_d23.bin ) >/dev/null 2>&1 \
    && fail_test "stock file name accepted as a Kalico image"

# Stock source: a staged release, a staged kalico set (its base), slot B original
(
  t113_ssh() { [[ "$1" == *"/staged"* ]] && echo "1.1.7.0"; }
  [[ "$(kalico_stock_source)" == "1.1.7.0|/mnt/UDISK/.k2openhost/mcu-fw/1.1.7.0" ]] || fail_test "release source"
)
(
  t113_ssh() { if [[ "$1" == *"/staged"* ]]; then echo "kalico-29b3dc-2bbd23"; else echo "1.1.7.0"; fi; }
  [[ "$(kalico_stock_source)" == "1.1.7.0|/mnt/UDISK/.k2openhost/mcu-fw/1.1.7.0" ]] || fail_test "kalico base source"
)
(
  t113_ssh() { :; }
  [[ "$(kalico_stock_source)" == "|/rom/usr/share/klipper/fw" ]] || fail_test "original source"
)

# A cancelled flash must not write to the printer nor call the updater
printf 'main' > "$TMP/fw/out/mcu0_120_G32-kal0_29b_3dc.bin"
printf 'nozzle' > "$TMP/fw/out/noz0_130_G30-kal0_2bb_d23.bin"
python3 - "$TMP/fw/out" <<'EOF'
import hashlib, json, os, sys
d = sys.argv[1]
s = {}
for t, f in (("main", "mcu0_120_G32-kal0_29b_3dc.bin"), ("nozzle", "noz0_130_G30-kal0_2bb_d23.bin")):
    s[t] = {"file": f, "sha256": hashlib.sha256(open(os.path.join(d, f), "rb").read()).hexdigest()}
json.dump(s, open(os.path.join(d, "summary.json"), "w"))
EOF
(
  connect() { :; }
  t113_ssh() {
    case "$1" in
      *"/staged"*) echo "1.1.7.0" ;;
      *) echo "$1" >> "$TMP/remote-writes" ;;
    esac
  }
  cmd_mcu_fw() { echo called > "$TMP/updater"; }
  mcu_kalico_flash <<<"yes" >/dev/null 2>&1
)
[[ ! -e "$TMP/remote-writes" ]] || fail_test "cancelled flash wrote to the printer"
[[ ! -e "$TMP/updater" ]] || fail_test "cancelled flash ran the updater"

# A changed image is refused before anything else
printf 'tampered' > "$TMP/fw/out/noz0_130_G30-kal0_2bb_d23.bin"
(
  connect() { fail_test "connected with a tampered image"; }
  mcu_kalico_flash <<<"FLASH KALICO MCU"
) >/dev/null 2>&1 && fail_test "tampered image accepted"

# Restore refuses when no Kalico set is staged
(
  connect() { :; }
  t113_ssh() { [[ "$1" == *"/staged"* ]] && echo "1.1.7.0"; }
  cmd_mcu_fw() { fail_test "restore ran the updater"; }
  mcu_kalico_restore
) >/dev/null 2>&1 && fail_test "restore without a Kalico set"

# Download: a release whose files match summary.json replaces out/
REL="$TMP/release/mcu-fw-test"
mkdir -p "$REL"
printf 'main-r' > "$REL/mcu0_120_G32-kal0_aaa_bbb.bin"
printf 'nozzle-r' > "$REL/noz0_130_G30-kal0_ccc_ddd.bin"
make_summary() {
python3 - "$REL" "$1" "$2" <<'EOF'
import hashlib, json, os, sys
d, main, nozzle = sys.argv[1:4]
s = {}
for t, f in (("main", main), ("nozzle", nozzle)):
    p = os.path.join(d, f)
    sha = hashlib.sha256(open(p, "rb").read()).hexdigest() if os.path.exists(p) else "0" * 64
    s[t] = {"file": f, "sha256": sha}
json.dump(s, open(os.path.join(d, "summary.json"), "w"))
EOF
}
fake_curl() {
  # curl -fsSL --max-time N -o DEST URL: serve URL from $TMP/release
  local dest="$5" url="$6"
  cp "$TMP/release/${url#"$KALICO_RELEASE_URL"/}" "$dest" 2>/dev/null
}
make_summary mcu0_120_G32-kal0_aaa_bbb.bin noz0_130_G30-kal0_ccc_ddd.bin
(
  curl() { fake_curl "$@"; }
  mcu_kalico_download mcu-fw-test >/dev/null 2>&1
) || fail_test "download refused a good release"
[[ "$(cat "$TMP/fw/out/noz0_130_G30-kal0_ccc_ddd.bin")" == "nozzle-r" ]] || fail_test "download did not replace out/"
[[ "$(kalico_built | awk '{print $1}' | tr '\n' ' ')" == "mcu0_120_G32-kal0_aaa_bbb.bin noz0_130_G30-kal0_ccc_ddd.bin " ]] \
    || fail_test "flash would not use the download"

# A file that does not match its hash, or a path in the summary, leaves out/ alone
printf 'tampered' > "$REL/mcu0_120_G32-kal0_aaa_bbb.bin"
(
  curl() { fake_curl "$@"; }
  mcu_kalico_download mcu-fw-test
) >/dev/null 2>&1 && fail_test "tampered download accepted"
printf 'main-r' > "$REL/mcu0_120_G32-kal0_aaa_bbb.bin"
make_summary ../mcu0_120_G32-kal0_aaa_bbb.bin noz0_130_G30-kal0_ccc_ddd.bin
(
  curl() { fake_curl "$@"; }
  mcu_kalico_download mcu-fw-test
) >/dev/null 2>&1 && fail_test "path in summary accepted"
[[ "$(cat "$TMP/fw/out/mcu0_120_G32-kal0_aaa_bbb.bin")" == "main-r" ]] || fail_test "failed download touched out/"
( mcu_kalico_download '../x' ) >/dev/null 2>&1 && fail_test "bad tag accepted"

echo "mcu-kalico tests passed"
