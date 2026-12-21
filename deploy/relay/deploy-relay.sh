#!/usr/bin/env bash
# deploy-relay.sh: place a relay bundle (build-relay.sh) on paladin and swap the running relay to it.
#
#   deploy/relay/deploy-relay.sh NAME        run from a machine that can ssh to catx-03 and catx-00
#   deploy/relay/deploy-relay.sh status      what is running now, and its log's first lines
#
# The bundle goes catx-03:$WORK/NAME -> paladin:/home/tfx/ariadne/NAME; earlier bundles stay where
# they are, so going back is `deploy-relay.sh <the previous NAME>`. The relay listens on 7700 (gRPC
# state), 7701 (gRPC media) and 7702 (WebSocket, which cyberpcangel.com/cyprty-ws tunnels to).
#
# The room's rules (room-rules.ari, beside this script: the stock person and the G1 a participant
# may pick) are written into the bundle at each deploy, so they change without a new bundle. Only a
# relay that runs the G1 is given them (--doc); any other runs the stock rules.
#
# The room's admin: with /home/tfx/ariadne/rcon-password on paladin (its first line the password,
# readable by tfx alone), the relay is started with it (--rcon-password-file), and an admin may
# change the rules while it runs (rules-change.sh). Without the file the room has no admin.
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
HOST=${HOST:-tfx@catx-00.tx.wtf}
# Where build-relay.sh left the bundle. The FQDN: a bare catx-03 resolves only where an ssh alias
# says so.
BUILD_HOST=${BUILD_HOST:-tfx@catx-03.tx.wtf}
WORK=${WORK:-/mnt/ramdisk/tfx/cyprty-relay}
ROOM=${ROOM:-standup}
in_paladin() { ssh -o BatchMode=yes "$HOST" "lxc exec paladin --project catx -- bash -s"; }

case "${1:-}" in
"" ) echo "usage: $0 NAME|status" >&2; exit 2 ;;
status)
  in_paladin <<'EOS'
pgrep -x arisrv -a || echo "no arisrv running"
for p in $(pgrep -x arisrv); do
  b=$(readlink -f /proc/$p/cwd); echo "bundle: $b"; cat "$b/BUILT-FROM" 2>/dev/null || true
done
EOS
  ;;
*)
  NAME=$1
  [[ "$NAME" =~ ^[A-Za-z0-9._-]+$ ]] || { echo "bad bundle name: $NAME" >&2; exit 2; }
  echo "=== copy the bundle catx-03 -> paladin ==="
  ssh -o BatchMode=yes "$BUILD_HOST" "test -x $WORK/$NAME/bin/arisrv && tar czf - -C $WORK $NAME" |
    ssh -o BatchMode=yes "$HOST" "lxc exec paladin --project catx -- bash -c 'mkdir -p /home/tfx/ariadne && rm -rf /home/tfx/ariadne/$NAME && tar xzf - -C /home/tfx/ariadne && chown -R tfx:tfx /home/tfx/ariadne/$NAME'"
  echo "=== swap the running relay (same ports) ==="
  { echo "B=/home/tfx/ariadne/$NAME ROOM=$ROOM"
    echo "cat > \$B/room-rules.ari <<'ROOM_RULES'"; cat "$HERE/room-rules.ari"; echo "ROOM_RULES"
    cat <<'EOS'
set -e
chown tfx:tfx $B/room-rules.ari
cat $B/BUILT-FROM
ldd $B/bin/arisrv | grep "not found" && { echo "FATAL: unresolved libraries"; exit 1; } || true
for p in $(pgrep -x arisrv); do echo "stopping $p: $(tr '\0' ' ' < /proc/$p/cmdline)"; kill $p; done
# Wait for it to go: it takes its ports with it, and a relay that starts while they are still held
# aborts ("bind failed ... Address already in use"; relay-4.0.4 took over 2 s on 2026-11-24).
for i in $(seq 30); do pgrep -x arisrv >/dev/null || break; sleep 1; done
if pgrep -x arisrv >/dev/null; then
  for p in $(pgrep -x arisrv); do echo "still running after 30 s, killing $p"; kill -9 $p; done
  sleep 1
fi
cd $B
# humanoid@1's G1: the robot's model the bundle carries (build-relay.sh), named for an arisrv that
# knows the flag (an older one would refuse it; it finds the model beside bin/ by itself anyway),
# and the room's rules that offer it (an arisrv without humanoid@1 would refuse them).
G1=()
if [[ -f share/mujoco-menagerie/unitree_g1/scene.xml ]] && grep -qa -- --mujoco-menagerie bin/arisrv; then
  G1=(--mujoco-menagerie "$B/share/mujoco-menagerie" --doc "$B/room-rules.ari")
fi
# Client ids and names across restarts (libcvc docs/roadmap/ARISRV_IDENTITY.md 2.10): the salt
# client ids are hashed with, and the clients (id, name, first and last seen, ban), kept outside
# the bundle so the next relay finds them. Owner-only. Only for an arisrv that knows the flags.
IDS=()
if grep -qa -- --clients-file bin/arisrv; then
  install -d -o tfx -g tfx -m 700 /home/tfx/ariadne/identity
  IDS=(--identity-salt-file /home/tfx/ariadne/identity/salt
       --clients-file /home/tfx/ariadne/identity/clients)
fi
# The room's admin (libcvc's rcon): the relay takes the password over TLS or the loopback only, so
# an admin calls from paladin itself (rules-change.sh).
ADMIN=()
if [[ -f /home/tfx/ariadne/rcon-password ]]; then
  ADMIN=(--rcon-password-file /home/tfx/ariadne/rcon-password)
  echo "admin: on (/home/tfx/ariadne/rcon-password)"
else
  echo "admin: none (no /home/tfx/ariadne/rcon-password)"
fi
sudo -u tfx setsid nohup env CVC_ARISRV_ROOM_DEBUG=1 ./bin/arisrv --room $ROOM \
  --state-listen 0.0.0.0:7700 --media-listen 0.0.0.0:7701 --ws-listen 0.0.0.0:7702 "${G1[@]}" \
  "${IDS[@]}" "${ADMIN[@]}" \
  > /home/tfx/ariadne/relay-${B##*/}.log 2>&1 < /dev/null &
sleep 3
head -5 /home/tfx/ariadne/relay-${B##*/}.log
grep -a '^\[arisrv\] rules:' /home/tfx/ariadne/relay-${B##*/}.log || true
grep -a '^\[arisrv\] clients:' /home/tfx/ariadne/relay-${B##*/}.log || true
pgrep -x arisrv -a || { echo "FATAL: the new relay is not running; its log ends:"
                        tail -5 /home/tfx/ariadne/relay-${B##*/}.log; exit 1; }
EOS
  } | in_paladin
  ;;
esac
