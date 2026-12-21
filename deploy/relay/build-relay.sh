#!/usr/bin/env bash
# build-relay.sh: make the room's relay (libcvc's arisrv, from its cvcpkg package) into a
# self-contained bundle, on catx-03, under its ramdisk (never in a home directory there: it is
# nearly full).
#
#   deploy/relay/build-relay.sh VERSION NAME
#
# VERSION is a libcvc release: 3.7.10, or 3.7.10+cvc.1 for one arisrv revision. `cvcpkg install`
# puts that arisrv and the libcvc of the same release, with libcvc's runtime closure (gRPC,
# protobuf, Jolt, libjpeg-turbo, ...), into the cvcpkg prefix $WORK/NAME.prefix. libcvc is pinned
# beside arisrv because the arisrv package leaves it unpinned: an older arisrv with the newest
# libcvc would not match its ABI.
#
# The prefix is ~550 MB, most of it headers, static libraries and tools. The bundle, $WORK/NAME,
# takes only what the relay runs: bin/arisrv, the libraries it loads in lib/ (the package's
# RUNPATH is $ORIGIN/../lib), and BUILT-FROM. deploy-relay.sh places it on paladin.
#
# It takes the same release's ari too (bin/ari, on the same lib/): rules-change.sh runs it on
# paladin, as the room's admin, to change the rules while the relay runs.
#
# humanoid@1's G1 (libcvc docs/roadmap/ARIADNE_WORLDS.md section 18.12): when this libcvc links
# MuJoCo (a release whose libcvc package carries it), the bundle takes the robot's model too, the
# Menagerie's unitree_g1 (its scene, its MJCF, the meshes the MJCF names and its BSD-3 LICENSE),
# from the mujoco-menagerie package, in share/mujoco-menagerie/: beside bin/, where arisrv finds it
# by itself, and deploy-relay.sh names it with --mujoco-menagerie. Without MuJoCo the relay walks
# humanoid@1's avatars as boxes, and the bundle has no model.
set -euo pipefail
[[ $# -eq 2 ]] || { echo "usage: $0 VERSION NAME" >&2; exit 2; }
VER=$1 NAME=$2
WORK=${WORK:-/mnt/ramdisk/tfx/cyprty-relay}
# `ssh tfx@catx-03.tx.wtf 'bash -s'` gets no ~/.local/bin on PATH, where catx-03's cvcpkg is.
CVCPKG=${CVCPKG:-$(command -v cvcpkg || echo "$HOME/.local/bin/cvcpkg")}
# cvcpkg's download cache too.
export XDG_CACHE_HOME=$WORK/cache
mkdir -p "$WORK" "$WORK/cache"

P=$WORK/$NAME.prefix
echo "=== cvcpkg install arisrv==$VER libcvc==${VER%%+*} ari==${VER%%+*} mujoco-menagerie ==="
rm -rf "$P"
"$CVCPKG" install "arisrv==$VER" "libcvc==${VER%%+*}" "ari==${VER%%+*}" mujoco-menagerie \
  --prefix "$P" \
  --platform linux --config release --link shared --no-fallback-to-source \
  > "$WORK/$NAME.install.log" 2>&1 || { tail -20 "$WORK/$NAME.install.log"; exit 1; }
installed() { "$CVCPKG" list --installed --prefix "$P" | awk -v n="$1" '$1 == n {print $2}'; }
ARISRV=$(installed arisrv) LIBCVC=$(installed libcvc) ARI=$(installed ari)
[[ -n "$ARISRV" && -n "$LIBCVC" && -n "$ARI" ]] ||
  { echo "FATAL: no arisrv, libcvc or ari in $P"; exit 1; }
[[ "${ARISRV%%+*}" == "${LIBCVC%%+*}" && "${ARI%%+*}" == "${LIBCVC%%+*}" ]] ||
  { echo "FATAL: arisrv $ARISRV, ari $ARI and libcvc $LIBCVC are not one release"; exit 1; }
echo "arisrv $ARISRV, ari $ARI, libcvc $LIBCVC"

echo "=== bundle $NAME ==="
O=$WORK/$NAME
rm -rf "$O"
mkdir -p "$O/bin" "$O/lib"
for exe in arisrv ari; do
  cp -L "$P/bin/$exe" "$O/bin/"
  readelf -d "$O/bin/$exe" | grep -q 'RUNPATH.*\$ORIGIN/\.\./lib' ||
    { echo "FATAL: $exe's RUNPATH is not \$ORIGIN/../lib"; exit 1; }
  LD_LIBRARY_PATH= ldd "$P/bin/$exe" | awk '/=> \// {print $3}' | grep -F "$P/" | sort -u |
    while read -r so; do cp -L -n "$so" "$O/lib/"; done
  if LD_LIBRARY_PATH= ldd "$O/bin/$exe" | grep "not found"; then
    echo "FATAL: $exe: unresolved libraries"; exit 1
  fi
done
G1="no G1 (this libcvc has no MuJoCo)"
if ls "$O/lib" | grep -q '^libmujoco\.so'; then
  G1_SRC=$P/share/mujoco-menagerie/unitree_g1 G1_DST=$O/share/mujoco-menagerie/unitree_g1
  [[ -f "$G1_SRC/scene.xml" ]] || { echo "FATAL: no mujoco-menagerie unitree_g1 in $P"; exit 1; }
  mkdir -p "$G1_DST/assets"
  cp "$G1_SRC/scene.xml" "$G1_SRC/g1.xml" "$G1_SRC/LICENSE" "$G1_DST/"
  grep -o 'file="[^"]*"' "$G1_SRC/g1.xml" | sed 's/^file="//; s/"$//' |
    while read -r m; do cp "$G1_SRC/assets/$m" "$G1_DST/assets/"; done
  G1="G1 from mujoco-menagerie $(installed mujoco-menagerie) ($(ls "$G1_DST/assets" | wc -l) meshes)"
fi
echo "arisrv $ARISRV, ari $ARI, libcvc $LIBCVC (cvcpkg linux $(uname -m) release shared), $G1, bundled on catx-03, glibc $(ldd --version | head -1 | awk '{print $NF}'), $(date -u +%Y-%m-%dT%H:%M:%SZ)" > "$O/BUILT-FROM"
cat "$O/BUILT-FROM"
echo "libs: $(ls "$O/lib" | wc -l), $(du -sh "$O" | cut -f1)"
rm -rf "$P"
echo "RELAY_BUILD_OK $O"
