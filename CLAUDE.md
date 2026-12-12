# CLAUDE.md

## Project

**Tank on a Grid** (working name): a turn-based tank on a grid, its turret aimed apart from the way it
drives. Started December 12, 2026 from Poips!' code and look. Odin compiled to `js_wasm32`. `DESIGN.md`
separates the user's decisions from provisional choices; record any new rule there with the date.

## Layout

- `game/`: rules and state (the tank, turns, commands, sounds, the picture's catch-up). No JS.
  `game_test.odin` is `#+build !js`.
- `src/web/main.odin` (`#+build js`): the renderer (camera, near-plane clipping, back-face culling, the
  tank's parts painted far to near), picking tiles under the pointer, HUD; imports `tank:game` through
  `-collection:tank=.`.
- `web/index.html`: the canvas shim (`poly`, `line`, m5x7 text, Web Audio `SOUNDS` ordered like
  `game.Sound`), input mapped to `game.Command`, footer back links. `__BUILD__` is stamped by `tools/build.sh`.

## Build and run

```bash
tools/test.sh
tools/build.sh      # --size for shipping
python3 -m http.server -d build/web 8073
```

The browser pane throttles frames: `memory.exports.qa_advance(secs)` steps and draws, `press(cmd)` sends a
command, `click(x, y, button)` clicks at a logical pixel (button 2 aims).

## Rules (from the vault's `Home.md`, `/home/yermom/git/bok-of-splorr/splorr`)

- Local only so far: no GitHub repo, no Pages, no itch.io page. Creating the repo, making it public, Pages,
  and every push or ship need the user's word ("push" is `git push`; "ship" is itch.io).
- GitHub Pages is the default for Odin/wasm games once the repo exists (`tools/pages.sh` builds `docs/`).
- Vault note: `Games/Tank on a Grid.md`.
