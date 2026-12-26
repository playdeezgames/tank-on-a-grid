# CLAUDE.md

## Project

**Tank on a Grid**: a turn-based tank on a grid, its turret aimed apart from the way it
drives. Started December 12, 2026 from Poips!' code and look. Odin compiled to `js_wasm32`. `DESIGN.md`
separates the user's decisions from provisional choices; record any new rule there with the date.

## Layout

- `game/`: rules and state (the tank, turns, commands, sounds, the picture's catch-up). No JS.
  `game_test.odin` is `#+build !js`.
- `src/web/main.odin` (`#+build js`): the renderer (camera, near-plane clipping, back-face culling, the
  tank's parts painted far to near), picking tiles under the pointer, HUD; imports `tank:game` through
  `-collection:tank=.`.
- `web/index.html`: the canvas shim (`poly`, `line`, m5x7 text, Web Audio `SOUNDS` ordered like
  `game.Sound`), input mapped to `game.Command`, footer back links, and a "Send feedback" link that stays
  hidden while `LL_KEY` is empty (no LootLocker game yet; the user's call). `__BUILD__` is stamped by `tools/build.sh`.

## Build and run

```bash
tools/test.sh
tools/build.sh      # --size for shipping
python3 -m http.server -d build/web 8073
```

The browser pane throttles frames: `memory.exports.qa_advance(secs)` steps and draws, `press(cmd)` sends a
command, `click(x, y, button)` clicks at a logical pixel (button 2 aims).

## Rules (from the vault's `Home.md`, `/home/yermom/git/bok-of-splorr/splorr`)

- Public repo `playdeezgames/tank-on-a-grid`; GitHub Pages serves `docs/` on `main` at
  https://playdeezgames.github.io/tank-on-a-grid/ (since December 26, 2026). `tools/pages.sh` builds `docs/`.
- itch.io: https://thegrumpygamedev.itch.io/tank-on-a-grid, a Draft since December 26, 2026 (edit id 5765199, no
  build uploaded); first release booked for January 4, 2027 (Coxswain 72). `tools/ship.sh` and the
  `shippit.sh` wrapper push only with `--push`, on the user's "ship", after `ship_today` in Coxswain. The copy
  in `ITCH_DESCRIPTION.md`, the cover and `devlog/20270104/` were approved by the user December 26, 2026.
- Every push or ship needs the user's word ("push" is `git push`; "ship" is itch.io).
- `tools/make_shots.sh` draws the screenshots and the cover from the real build (`tools/shots.mjs` sets up
  each scene with the `qa_` exports).
- Vault note: `Games/Tank on a Grid.md`.
