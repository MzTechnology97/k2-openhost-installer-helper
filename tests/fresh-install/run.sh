#!/usr/bin/env bash
# 'install full' on a clean Debian with no printer connected, as a new user
# runs it: it must end well, Moonraker and Mainsail must answer, Klipper must
# load the K2 profile up to the missing serial ports, and a second run must
# change nothing. Needs Docker and the network (about 5 minutes).
#   tests/fresh-install/run.sh [debian:trixie | debian:bookworm]
# KALICO_BRANCH selects the Kalico branch to install.
set -euo pipefail
BASE="${1:-debian:trixie}"
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
NAME="k2oh-fresh-install-$$"
trap 'docker rm -f "$NAME" >/dev/null 2>&1' EXIT
fail_test() { echo "FAIL: $*" >&2; exit 1; }
in_host() { docker exec "$NAME" su - pi -c "export KALICO_BRANCH=${KALICO_BRANCH:-k2-pro-openhost}; cd k2-openhost-installer-helper; $1"; }

docker build -q --build-arg "BASE=$BASE" -t k2oh-fresh-install "$ROOT/tests/fresh-install"
docker run -d --name "$NAME" --privileged --cgroupns=host -v /sys/fs/cgroup:/sys/fs/cgroup:rw \
    --tmpfs /run --tmpfs /tmp:exec k2oh-fresh-install >/dev/null
sleep 5
docker cp "$ROOT" "$NAME:/home/pi/k2-openhost-installer-helper"
docker exec "$NAME" chown -R pi: /home/pi/k2-openhost-installer-helper

in_host './helper.sh --yes install full' || fail_test "the full install failed"

curl_ok() { in_host "curl -fsS --retry 10 --retry-delay 2 --retry-all-errors $1" >/dev/null || fail_test "no answer from $1"; }
curl_ok http://127.0.0.1:7125/server/info
curl_ok http://127.0.0.1/index.html
in_host 'curl -fsS http://127.0.0.1:7125/server/info' | python3 -c '
import json, sys
info = json.load(sys.stdin)["result"]
sys.exit("Moonraker failed components: %s" % info["failed_components"] if info["failed_components"] else 0)
' || fail_test "Moonraker did not load moonraker.conf"

in_host 'sudo systemctl stop klipper; timeout 30 ~/klippy-env/bin/python ~/klipper/klippy/klippy.py ~/printer_data/config/printer.cfg -l /tmp/klippy-test.log -I /tmp/klippy-test; true'
in_host 'grep -q "Unable to open serial port.*k2-main" /tmp/klippy-test.log' \
    || { in_host 'tail -30 /tmp/klippy-test.log'; fail_test "Klipper does not load the installed configuration"; }

in_host './helper.sh --yes install core' || fail_test "the second run failed"
kept="$(in_host 'find ~/printer_data/config -name "*.k2oh-new" ! -name "printer.cfg.k2oh-new"')"
[[ -z "$kept" ]] || fail_test "the second run found changed files: $kept"
echo "OK: full install on $BASE"
