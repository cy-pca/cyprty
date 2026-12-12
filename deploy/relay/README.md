# The room's relay

cyprty's room is served by libcvc's `arisrv` on **paladin** (an instance on catx-00), listening on:

| port | what |
|---|---|
| 7700 | gRPC state (native clients) |
| 7701 | gRPC media |
| 7702 | WebSocket (browsers); https://cyberpcangel.com/cyprty-ws tunnels here |

It runs the room `standup`, with `CVC_ARISRV_ROOM_DEBUG=1` (a per-participant line every ~5 s in
`/home/tfx/ariadne/relay-<bundle>.log`).

The relay is libcvc's `arisrv` package. On catx-03, under its ramdisk, `build-relay.sh` runs
`cvcpkg install arisrv` for a libcvc release, with that release's libcvc, and makes the install
into a self-contained bundle: `bin/arisrv`, the libraries it loads in `lib/`, and `BUILT-FROM`
(the arisrv and libcvc package versions). `deploy-relay.sh` places the bundle on paladin:

```bash
ssh tfx@catx-03.tx.wtf 'bash -s' -- 3.7.10 relay-3.7.10 < deploy/relay/build-relay.sh
bash deploy/relay/deploy-relay.sh relay-3.7.10
bash deploy/relay/deploy-relay.sh status
```

**humanoid@1's G1.** A libcvc release whose package links MuJoCo (transfix/libcvc#1756 and after)
runs humanoid@1's avatars as the Unitree G1 walking in MuJoCo on the relay, and sends each robot's
joints in the pose stream so every client draws it. `build-relay.sh` then bundles the robot's model
too: `cvcpkg install mujoco-menagerie` beside arisrv, and the Menagerie's `unitree_g1` (its scene,
its MJCF, the meshes the MJCF names and its BSD-3 LICENSE, about 20 MB) copied into the bundle's
`share/mujoco-menagerie/`, where arisrv finds it beside `bin/`. `deploy-relay.sh` names it with
`--mujoco-menagerie` when the bundle's arisrv knows the flag. `BUILT-FROM` says whether a bundle has
the G1. An older release bundles as before: no MuJoCo, no model.

**The room's rules** are `room-rules.ari`: the stock person first, as every avatar starts, and the G1
beside it, which a participant picks with the Avatar window's Body picker (a per-person pick, not
every avatar). `deploy-relay.sh` writes it into the bundle at each deploy and passes it with `--doc`
to a relay that runs the G1; the room's scene stays the stock world's. Any other relay runs the
stock rules, the person alone. The relay's log says what the room offers (`[arisrv] rules: ... or
picked: g1 ...`), and `deploy-relay.sh` prints those lines.

The bundle carries libcvc's libraries itself, so paladin needs no cvcpkg. `build-relay.sh` stops if
arisrv's RUNPATH isn't `$ORIGIN/../lib`, if `ldd` finds a library missing, or if arisrv and libcvc
come from different releases.

`deploy-relay.sh` stops the running arisrv and starts the new bundle on the same ports. Earlier
bundles stay in `/home/tfx/ariadne/`, so going back is `deploy-relay.sh <the previous name>`.
A browser client and the relay must come from compatible libcvc trees: deploy the relay before a
page that needs it.
