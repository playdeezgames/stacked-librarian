# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project

**Stacked Librarian of SPLORR!!** (the user's title, December 18, 2026) is a browser game in VHS Bootlegger
of SPLORR!!'s style (repo `copy-the-tapes`): a first-person wireframe 3D room, facing only the four cardinal
directions, where the player catalogues a house's books: take a book from a box, shoot it at the camera stand
(turning it over when the ISBN is on the back), look it up at a terminal (working out an ISBN from a spine
number for old books), and shelve it, series books in their numbered slots. One house of 72 books, then an
end card. Odin compiled to `js_wasm32`. `DESIGN.md` separates the user's decisions from provisional choices;
record any new rule there with the date.

## Layout

- `game/`: all rules and state (room grid, stations, house generation with made-up books, the camera stand,
  terminal timers, bookcases, sound queue, the bottom-line description of the faced station). No JS, no
  `core:os`. `game_test.odin` is `#+build !js` and includes a scripted player that catalogues a whole house
  with real commands.
- `src/web/main.odin` (`#+build js`): the wireframe renderer (from Bootlegger: camera, near-plane clipping,
  back-face culling, painter's order by cell, leaning in at the stand, terminals and boxes), the stations and
  books, the HUD, saving and the QA exports; imports `sl:game` through `-collection:sl=.`.
- `web/index.html`: the canvas shim (`poly`, `line`, m5x7 text, Web Audio sounds in `SOUNDS`, ordered like
  `game.Sound`, the music loop), the saved house in `localStorage`, key, pointer and gamepad input mapped to
  `game.Command`, footer back links. No LootLocker feedback link yet (it needs a LootLocker game in the
  user's console).
- `tools/make_art.sh` renders `assets/cover.png` and `assets/screenshots/` from the game in headless Chrome
  (scenes in `tools/art.js`).

## Build and run

```bash
tools/test.sh
tools/build.sh      # --size for shipping
python3 -m http.server -d build/web 8097
```

The browser pane throttles frames between tool calls; `memory.exports.qa_advance(secs)` steps the game and
draws, `memory.exports.press(cmd)` sends a command (0 forward, 1 back, 2/3 turn, 4/5 sidestep, 6 action).
`qa_stand(kind)`, `qa_term(i, kind, state, steps)`, `qa_shelve(n)`, `qa_nearly_done()` and `qa_reset()`
stage scenes.

## Rules

- Never `git push`, ship (`shippit.sh --push`) or make the repo public unless the user says so.
- The tedium is the point: do not add upgrades or variety unless the user asks; the user adds the
  incremental layer.
- Book titles and authors stay made up; nothing from the Media library's real records goes in.
