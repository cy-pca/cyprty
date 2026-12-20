#!/usr/bin/env bash
# tests/run.sh: cyprty's Ariadne document tests, against a relay of their own.
#
#   tests/run.sh [BIN]
#
# BIN is the bin/ of a cvcpkg prefix with ari, arigl and arisrv from one libcvc release (4.0.19 or
# newer):
#
#   cvcpkg install ari==4.0.19 arigl==4.0.19 arisrv==4.0.19 --prefix P
#   tests/run.sh P/bin
#
# (default: $CYPRTY_TEST_BIN, else the directory of the `ari` on PATH). arigl test needs a GL
# context: a desktop, or Xvfb and Mesa's llvmpipe on a CI runner (.github/workflows/ci.yml).
#
# With CVC_ARI_COVERAGE=DIR set, ari and arigl each write a coverage shard into DIR (libcvc's
# docs/ARIADNE.md section 13); `ari coverage report --code-base ci/ari_coverage/code_base.txt`
# reads them. The relay is not measured: this script kills it.
#
# What runs, in order (each step says "ok" or "FAIL"; the script exits 1 if any failed):
#   1. The room's rules the relay refuses: arisrv --doc on copies of deploy/relay/room-rules.ari,
#      each with one rule broken (a limit passed, a body not positive, a controller no kernel
#      runs, a skin with no file, malformed YAML, ...), must exit 2 before it listens, saying why.
#   2. The room's rules as deployed: arisrv --doc deploy/relay/room-rules.ari, as deploy-relay.sh
#      starts it, on loopback ports it picks; its "[arisrv] rules:" lines must say what the rules
#      say (the bodies, their controllers, the speed cap).
#   3. ari test --relay on deploy/relay/room-rules.ari: its tests ask that relay for bodies.
#   4. A peer (tests/peer.ari, carol), then arigl test --relay on share/cyprty/main.ari.
set -uo pipefail

here=$(cd "$(dirname "$0")" && pwd)
repo=$(cd "$here/.." && pwd)
bin=${1:-${CYPRTY_TEST_BIN:-}}
if [[ -z "$bin" ]]; then
  ari_on_path=$(command -v ari || true)
  [[ -n "$ari_on_path" ]] || { echo "usage: $0 BIN (a prefix's bin/ with ari, arigl and arisrv)" >&2; exit 2; }
  bin=$(dirname "$ari_on_path")
fi
for h in ari arigl arisrv; do
  [[ -x "$bin/$h" || -x "$bin/$h.exe" ]] || { echo "run.sh: no $h in $bin" >&2; exit 2; }
done
ARI=$bin/ari ARIGL=$bin/arigl ARISRV=$bin/arisrv

work=$(mktemp -d)
room=cyprty-ci
pids=()
# Stop a background job. Under Git Bash (MSYS) a signal to the job may leave the native program
# running, so stop its Windows process tree too.
stop_pid() {
  local p=$1
  if [[ -r /proc/$p/winpid ]]; then
    taskkill //F //T //PID "$(cat "/proc/$p/winpid")" > /dev/null 2>&1 || true
  fi
  kill "$p" 2>/dev/null || true
  wait "$p" 2>/dev/null || true
}
stop_all() {
  local p
  for p in "${pids[@]+"${pids[@]}"}"; do stop_pid "$p"; done
  pids=()
}
# Run a command with its output in LOG, for at most LIMIT seconds; its exit status, or 124 if it
# was stopped.
run_bounded() { # LIMIT LOG CMD...
  local limit=$1 log=$2 p start=$SECONDS
  shift 2
  "$@" > "$log" 2>&1 &
  p=$!
  while kill -0 "$p" 2>/dev/null; do
    if (( SECONDS - start >= limit )); then stop_pid "$p"; return 124; fi
    sleep 0.2
  done
  wait "$p"
}
# Wait at most LIMIT seconds for a fixed string in FILE while job PID runs.
wait_for() { # LIMIT FILE STRING PID
  local start=$SECONDS
  until grep -qF -- "$3" "$2" 2>/dev/null; do
    kill -0 "$4" 2>/dev/null || return 1
    (( SECONDS - start < $1 )) || return 1
    sleep 0.2
  done
}
trap 'stop_all; [[ -n "${CYPRTY_TEST_KEEP:-}" ]] && echo "run.sh: kept $work" || rm -rf "$work"' EXIT

failed=0
ok() { echo "ok   $*"; }
fail() { echo "FAIL $*"; failed=1; }

# Each client its own device identity (test seeds, as libcvc's relay pair tests use): without one a
# native client takes the machine's device key, so every client here would be one device to the
# relay, which keeps one name per device. It also leaves the user's own key file alone.
client_env() { # NAME SEED_BYTE
  echo "CVC_DEVICE_ID=cyprty-$1" "CVC_DEVICE_KEY=$(printf "$2%.0s" $(seq 32))"
}

cd "$repo"

# ── 1. Rules the relay refuses ──────────────────────────────────────────────────────────────────
# Each case: a name, a sed script that breaks one rule, and what arisrv must say (a fixed string).
rules=deploy/relay/room-rules.ari
broken=(
  "g1_max_vx_past_its_policy|s/max_vx: 1.0,/max_vx: 1.01,/|humanoid@1's max_vx must be above 0 and at most 1 m/s"
  "g1_max_vx_zero|s/max_vx: 1.0,/max_vx: 0,/|humanoid@1's max_vx must be above 0 and at most 1 m/s"
  "g1_massless|s/mass: 35,/mass: 0,/|archetype 'g1': body mass, width, height and density must be positive"
  "person_negative_height|s/height: 1.7,/height: -1.7,/|archetype 'person': body mass, width, height and density must be positive"
  "g1_on_an_undefined_controller|s/controllers: \[humanoid@1\]/controllers: [humanoid@2]/|archetype 'g1' allows controller 'humanoid@2', which controllers: does not define"
  "g1_on_no_controller|s/controllers: \[humanoid@1\]/controllers: []/|archetype 'g1' allows no controller"
  "humanoid_version_unknown|s/kernel: humanoid, version: 1,/kernel: humanoid, version: 2,/|this build has no kernel humanoid@2"
  "kernel_unknown|s/kernel: humanoid,/kernel: hexapod,/|this build has no kernel hexapod@1"
  "archetype_id_not_a_name|s/^      g1:/      g-1:/|archetype 'g-1': an id must be a name"
  "g1_skin_names_no_file|s/skin: { file: g1_mannequin.skn, texture:/skin: { texture:/|skin: names no file:"
  "g1_skin_not_a_file|s/skin: { file: g1_mannequin.skn, texture: g1_mannequin.png }/skin: [g1_mannequin.skn]/|skin: expects an SKN file's name, or {file:, texture:}"
  "malformed_yaml|s/controllers: \[walker@2\] }/controllers: [walker@2] /|room-rules.ari"
  "too_new_for_this_relay|s/min_libcvc: 4.0.17/min_libcvc: 99.0.0/|99.0.0"
)
for c in "${broken[@]}"; do
  IFS='|' read -r name script want <<< "$c"
  mkdir -p "$work/broken/$name"
  copy=$work/broken/$name/room-rules.ari
  sed "$script" "$rules" > "$copy"
  if cmp -s "$rules" "$copy"; then fail "rules refused: $name (the sed changed nothing)"; continue; fi
  out=$work/broken/$name/arisrv.log
  run_bounded 60 "$out" env -u CVC_ARI_COVERAGE "$ARISRV" --room "$room" --doc "$copy" \
    --state-listen 127.0.0.1:0 --media-listen 127.0.0.1:0 --ws-listen 127.0.0.1:0
  status=$?
  if [[ $status -eq 2 ]] && grep -qF -- "$want" "$out"; then
    ok "rules refused: $name"
  else
    fail "rules refused: $name: arisrv exited $status (want 2, saying \"$want\"):"
    sed 's/^/     /' "$out" | tail -5
  fi
done

# ── 2. The rules as deployed ─────────────────────────────────────────────────────────────────────
relay_log=$work/relay.log
env -u CVC_ARI_COVERAGE "$ARISRV" --room "$room" --doc "$rules" \
  --state-listen 127.0.0.1:0 --media-listen 127.0.0.1:0 --ws-listen 127.0.0.1:0 > "$relay_log" 2>&1 &
pids+=($!)
wait_for 60 "$relay_log" "serving room '$room'" "${pids[0]}"
port=$(sed -n "s/^\[arisrv\] relay up .*| state=127\.0\.0\.1:\([0-9]*\) .*/\1/p" "$relay_log" | head -1)
if [[ -z "$port" ]] || ! grep -qF "serving room '$room'" "$relay_log"; then
  fail "relay: arisrv --doc $rules did not come up:"
  sed 's/^/     /' "$relay_log" | tail -20
  exit 1
fi
url=grpc://127.0.0.1:$port
ok "relay: arisrv --doc $rules serves room '$room' at $url"
for want in \
  "[arisrv] rules: $rules: avatars are person (70 kg, 0.50 x 0.50 x 1.70 m) on walker@2, at most 4.0 m/s" \
  "[arisrv] rules: or picked: g1 (35 kg, 0.45 x 0.45 x 1.32 m) on humanoid@1"; do
  if grep -qF -- "$want" "$relay_log"; then ok "relay says: ${want#\[arisrv\] }"; else fail "relay never said: $want"; fi
done

# ── 3. The rules' tests ──────────────────────────────────────────────────────────────────────────
if env $(client_env rules c3) "$ARI" test --timeout 120 --relay "$url" --relay-room "$room" \
     --set room="$room" "$rules"; then
  :
else
  failed=1
fi

# ── 4. main.ari, with a peer in the room ─────────────────────────────────────────────────────────
peer_log=$work/peer.log
env $(client_env peer b2) "$ARI" test --timeout 300 --relay "$url" --relay-room "$room" \
  --set room="$room" tests/peer.ari > "$peer_log" 2>&1 &
peer_pid=$!
pids+=("$peer_pid")
# ari's "relay: joined" goes to stderr as it happens (the test's print reaches a file only when ari
# exits); carol's name follows it, and main.ari's tests wait for her row.
if wait_for 60 "$peer_log" "ari: relay: joined" "$peer_pid"; then
  ok "peer: in the room"
else
  fail "peer: never joined the room:"
  sed 's/^/     /' "$peer_log" | tail -10
fi
# What the conference host (arigl's ConferenceSession) sets before the document loads, and what its
# voice monitor seeds for the Audio window (libcvc's voice_monitor.h): arigl test's --relay join
# has neither.
env $(client_env main a1) "$ARIGL" test --timeout 180 --relay "$url" --relay-room "$room" \
  --set conf.room="$room" --set conf.self=alice --set cam_synthetic=1 \
  --set audio.window_s=30 --set audio.device_ms=0 --set audio.ahead_ms=0 \
  share/cyprty/main.ari 2>&1 | grep -v '^cvcGL: '
[[ ${PIPESTATUS[0]} -eq 0 ]] || failed=1

stop_all
if [[ $failed -ne 0 ]]; then
  echo "tests/run.sh: FAILED (the relay's log follows)"
  sed 's/^/     /' "$relay_log" | grep -v '^     \[arisrv\] server document: test ' | tail -30
  exit 1
fi
echo "tests/run.sh: all passed"
