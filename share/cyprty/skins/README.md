# The G1's skin

The room's `g1` avatar (deploy/relay/room-rules.ari) names `skin: {file: g1_mannequin.skn,
texture: g1_mannequin.png}`. Each client draws that mesh over the G1's bodies from the joint
block it gets from the relay (transfix/libcvc#1885, libcvc 4.0.19 on). The page preloads these
files beside `main.ari` and finds them through `CVC_AVATAR_SKINS` (`ariadne.config.json`). A
native client finds them in a prefix with mujoco-characters installed. A client that has neither
draws the robot's boxes.

The files are copies of mujoco-characters 0.3.0+cvc.1's `share/mujoco-characters/skins/`, as
cvcpkg.org publishes it (cy-pca/mujoco-characters `skins/`, made by its `tools/make_skins.py`):

| File | sha256 |
| --- | --- |
| `g1_mannequin.skn` | `c86213af4f3039e2404cf26e3a337c903b9c225dfe78907d53548a83d33bd2c1` |
| `g1_mannequin.png` | `20890d329208686298777cd37bdbff75a11a61e83ed1feb37c30aebbe38bf891` |
| `LICENSE.unitree_g1` | `f06e3555fa07ac5bf70d2b7ceaad3d9a2ec32d46edc582b9b9d60ccb752fdb68` |

Everything in them is made by mujoco-characters, except the bones' bind poses, which are the G1's
bodies from mujoco-menagerie (BSD-3-Clause, Unitree Robotics): `LICENSE.unitree_g1`.
To take a newer skin, copy the package's files here and update this table.
