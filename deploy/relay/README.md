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

**Changing the rules.** There are two ways:

- **In the document, from the next deploy.** Edit `room-rules.ari` under `world:` (the libcvc
  `world:` block: archetypes, the room's policy with its energy budget, the controllers' params
  and their own policies), then run `deploy-relay.sh` with the running bundle's name. The relay
  restarts, so everyone in the room rejoins. `tests/run.sh` checks the file. From the first libcvc
  release with transfix/libcvc#2020:
  - **Each controller may have its own policy**, under `controllers: <id>: policy:`: its avatars'
    `max_speed`, `allow_vertical`, and any energy key (`enabled`, `force_max`, `power_max`,
    `power_rest`, `reserve_max`, `transport_cost`, `run_cost`, `empty`, `recover_fraction`). A key
    it leaves out is the room's (`avatars: policy:`). So the G1 (`humanoid@1`) can have a battery's
    reserve and no rest power while people (`walker@2`) keep the room's budget; each avatar's
    ledger books what it spent under its own.
  - **The run knobs:** `run_cost` (the room's or a controller's energy) and `run_speed` in a
    controller's `params:`. Left out, they are the defaults: running costs 0.4 m g per metre
    against walking's 0.2, a person runs at 4 m/s, and the G1's run is its 1.0 m/s `max_vx`.
- **Live, as the room's admin.** `rules-change.sh FILE` sends FILE, a `world:` block's content, to
  the running relay. The relay amends the rules in force with it: a controller named keeps what
  FILE leaves out, so one key of the G1's policy can change alone, and `~` gives a key back to the
  room's. It checks the result as it checks `room-rules.ari`, and every holon switches on the same
  tick, half a second on. Nobody rejoins. The script's header has an example.
  - A block that doesn't hold changes nothing, and the script prints why.
  - A change lasts until the relay restarts. To keep one, put it in `room-rules.ari` as well.

  It needs:
  - a relay from the first libcvc release with transfix/libcvc#2020 (its `server.rules`), in a
    bundle that has `bin/ari`, which `build-relay.sh` adds;
  - an admin password on paladin, created once by whoever runs the room. Create it with
    `install -m 600 -o tfx -g tfx /dev/null /home/tfx/ariadne/rcon-password`, then write the
    password as its first line.

  `deploy-relay.sh` starts the relay with the password when the file is there, and says
  `admin: on`; without it, the room has no admin. The relay takes the password only over TLS or
  the loopback, so `rules-change.sh` runs the bundle's `ari` on paladin itself, and the password
  never leaves it.

The bundle carries libcvc's libraries itself, so paladin needs no cvcpkg. `build-relay.sh` stops if
the RUNPATH of arisrv or ari isn't `$ORIGIN/../lib`, if `ldd` finds a library missing, or if
arisrv, ari and libcvc come from different releases.

`deploy-relay.sh` stops the running arisrv and starts the new bundle on the same ports. Earlier
bundles stay in `/home/tfx/ariadne/`, so going back is `deploy-relay.sh <the previous name>`.
A browser client and the relay must come from compatible libcvc trees: deploy the relay before a
page that needs it.
