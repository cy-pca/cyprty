# cyprty roadmap

## 1. Off libcvc's own build, onto the stock page

Until now cyprty was a separate wasm build inside libcvc (`cyprty`, with its own page), deployed
by hand. It now becomes documents run by the stock `arigl-web` package. What that takes:

- [x] libcvc: the stock page reads what a conference client needs from its config (`{ws_origin}`,
      `url_env`, `fragment_env`, `device_identity`, the audio unlock, `fullscreen_button`), and
      the `arigl-web` recipe builds the single-threaded package with the WebSocket transport, Jolt,
      Opus and device keys.
      [transfix/libcvc#989](https://github.com/transfix/libcvc/pull/989).
- [x] cvcpkg.org: a wasm `protobuf` ([cy-pca/cvcpkg#541](https://github.com/cy-pca/cvcpkg/pull/541)),
      then a libcvc release whose `arigl-web` has the above: libcvc 3.7.9
      ([transfix/libcvc#1015](https://github.com/transfix/libcvc/pull/1015)). `main.ari` follows
      the baseline app at 3.7.9 (room chat and direct messages, touch scrolling) and needs it
      (`min_libcvc: 3.7.9`).
- [ ] catx-00: the `deploy-cyprty` forced-command action, and `/root/cyprty-deploy.sh` in the
      cyberpcangel instance ([deploy/cyberpcangel/README.md](../deploy/cyberpcangel/README.md)).
- [ ] The first deploy from this repository, then the `workflow_run` trigger (deploy after `ci`
      on a push to main), as cy-pca/nicotina has.
- [ ] libcvc drops its `cyprty` build target and page.
- [x] `ci` runs the documents: a packaged arigl joining a local relay (tests/run.sh).

## 2. Built on the baseline

libcvc keeps the reusable conference components (camera, avatar, users, chat, ...) and a baseline
Ariadne conference app. When that app ships as a `cvc://` document, `main.ari` loads it instead
of carrying a copy, and adds cyprty's own windows and branding.

- [ ] libcvc: the conference app as a component library, `cvc://components/conference.ari` (its
      windows as units, its tick as functions an app calls all or some of), with the baseline
      document built from it
      ([transfix/libcvc#1422](https://github.com/transfix/libcvc/pull/1422)).
- [ ] `main.ari` imports it and keeps only what is cyprty's (its name and menus), needing the
      libcvc release that ships it (`min_libcvc`). The room's look then comes from the relay's
      world (no `scene:` block here), so the relay deploys from the same release.
- [ ] cyprty's own windows and branding beside the library's.

## 3. A branded app

cyprty's own look and name, beyond the baseline.
