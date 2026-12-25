#!/usr/bin/env bash
# rules-change.sh: change the running room's rules without restarting the relay, as its admin.
#
#   deploy/relay/rules-change.sh FILE      run from a machine that can ssh to catx-00
#
# FILE is a world: block's content, written as room-rules.ari writes what is under world:, for
# example, to make running dearer for everyone, and give the G1 a slower walk and a battery of its
# own (half a megajoule, no rest power) while people keep the room's budget:
#
#   avatars:
#     policy:
#       energy: { run_cost: 0.5 }
#   controllers:
#     humanoid@1:
#       params: { walk_speed: 0.6 }
#       policy: { max_speed: 1.0, energy: { reserve_max: 500000, power_rest: 0 } }
#
# The relay amends the rules in force with it: a room policy key given (avatars: policy:) replaces
# that key; a controller named keeps what the block leaves out, each param and each key of its own
# policy: given replacing that one, and ~ giving a policy key back to the room's; archetypes:
# replaces the list. Each controller's policy (max_speed, allow_vertical, and the energy keys:
# enabled, force_max, power_max, the refills refill_rest, refill_walk, refill_run and
# refill_exhausted (libcvc 4.0.24 on; power_rest sets each not given), reserve_max, transport_cost,
# run_cost, empty, recover_fraction) sets how its avatars move and spend, over the room's. It
# checks the result as it checks room-rules.ari, and a block that does not hold changes nothing.
# Every holon (the relay's and each client's) switches to the new rules on the same tick, half a
# second on.
# vehicles: stay room-rules.ari's. (libcvc's server.rules, an admin's call; ARIADNE_WORLDS.md
# section 3.)
#
# A change lasts until the relay restarts: deploy-relay.sh starts it with room-rules.ari again. To
# keep one, put it in room-rules.ari too, and it holds from the next deploy.
#
# The relay must have an admin: a bundle whose arisrv has server.rules (transfix/libcvc#2020, in
# the first libcvc release after it) and its ari, started with /home/tfx/ariadne/rcon-password on
# paladin (deploy-relay.sh, README.md). The bundle's ari joins the room from paladin itself, over
# the loopback, where the relay takes the password without TLS; the password is read there and
# goes nowhere else.
set -euo pipefail
[[ $# -eq 1 && -f "$1" ]] || { echo "usage: $0 FILE (a world: block's content)" >&2; exit 2; }
HOST=${HOST:-tfx@catx-00.tx.wtf}
ROOM=${ROOM:-standup}
[[ "$ROOM" =~ ^[A-Za-z0-9._-]+$ ]] || { echo "bad room name: $ROOM" >&2; exit 2; }
in_paladin() { ssh -o BatchMode=yes "$HOST" "lxc exec paladin --project catx -- bash -s"; }

{ echo "ROOM=$ROOM"
  echo "RULES_B64=$(base64 -w0 < "$1")"
  cat <<'EOS'
set -euo pipefail
PW=/home/tfx/ariadne/rcon-password
p=$(pgrep -x arisrv | head -1 || true)
[[ -n "$p" ]] || { echo "FATAL: no relay is running"; exit 1; }
B=$(readlink -f /proc/$p/cwd)
LOG=/home/tfx/ariadne/relay-${B##*/}.log
echo "relay: $B ($(cat "$B/BUILT-FROM" 2>/dev/null | cut -d, -f1-2))"
tr '\0' ' ' < /proc/$p/cmdline | grep -q -- --rcon-password-file ||
  { echo "FATAL: the relay has no admin: it was started without $PW (deploy-relay.sh)"; exit 1; }
grep -qa 'server\.rules' "$B/bin/arisrv" ||
  { echo "FATAL: this relay's arisrv has no server.rules (transfix/libcvc#2020 on)"; exit 1; }
[[ -x "$B/bin/ari" ]] ||
  { echo "FATAL: $B has no bin/ari (a bundle from before build-relay.sh took it)"; exit 1; }
T=$(umask 077; mktemp -d)
trap 'rm -rf "$T"' EXIT
# The text as an ari string: backslashes and quotes escaped, each line ended by \n.
quote() { sed -e 's/\\/\\\\/g' -e 's/"/\\"/g' | awk 'BEGIN { ORS = "\\n" } { print }'; }
rules=$(echo "$RULES_B64" | base64 -d | tr -d '\r' | quote)
pw=$(head -1 "$PW" | tr -d '\r\n' | sed -e 's/\\/\\\\/g' -e 's/"/\\"/g')
before=$(grep -ac 'changes the rules from tick' "$LOG" || true)
(umask 077; cat > "$T/change.ari") <<ARI
meta: { name: a change to the room's rules }
tests:
  change: |
    (assert (get-attr (room-call "server.rcon" "$pw") "admin") "the relay refused the password")
    (print "server.rules:" (room-call "server.rules" "$rules"))
ARI
chown -R tfx:tfx "$T"
# ari's own result line says whether the call raised (the password refused, the rules not holding,
# and why); the relay's log says whether it took them.
sudo -u tfx env CVC_DEVICE_ID=cyprty-rules-change "$B/bin/ari" test --timeout 30 \
  --relay grpc://127.0.0.1:7700 --relay-room "$ROOM" "$T/change.ari" 2>&1 |
  grep -v '^ari: relay:' || true
if [[ $(grep -ac 'changes the rules from tick' "$LOG" || true) -gt $before ]]; then
  grep -a 'changes the rules from tick' "$LOG" | tail -1
  exit 0
fi
echo "FATAL: the relay did not take the change; its log ends:"
tail -5 "$LOG"
exit 1
EOS
} | in_paladin
