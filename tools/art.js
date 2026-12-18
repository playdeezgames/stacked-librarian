// Scripted scenes for tools/make_art.sh. Injected into a copy of the build (build/art), never shipped. The
// scene is the page's hash. Each scene is staged through the game's QA exports, drawn once, and the canvas is
// written into <pre id="art"> as a PNG data URL for --dump-dom.
//  1 title   2 the camera stand   3 a terminal looking a book up   4 the series cases
//  5 the standalone cases   6 the book boxes   7 the end card
(async () => {
  const wait = (ms) => new Promise((r) => setTimeout(r, ms));
  while (!(memory.exports && memory.exports.qa_advance && fontAdvance.length)) await wait(20);
  const e = memory.exports;
  const scene = parseInt(location.hash.slice(1), 10) || 1;
  const FWD = 0, BACK = 1, LEFT = 2, RIGHT = 3, SLEFT = 4, SRIGHT = 5, ACT = 6;
  const FRONT = 0, SPINE = 2; // game.Kind
  const STEPS = 2, RUNNING = 3; // game.Term_State
  const press = (...cmds) => { for (const c of cmds) e.press(c); };
  switch (scene) {
    case 1: break;
    case 2: e.qa_reset(); e.qa_stand(FRONT); break;
    case 3: e.qa_reset(); e.qa_term(0, SPINE, STEPS, 2); e.qa_term(2, FRONT, RUNNING, 0); e.qa_term(1, FRONT, RUNNING, 0); break;
    case 4: e.qa_reset(); e.qa_shelve(55); press(BACK); break;
    case 5: e.qa_reset(); e.qa_shelve(55); press(RIGHT, RIGHT); break;
    case 6: e.qa_reset(); e.qa_shelve(20); press(LEFT, FWD, FWD, SRIGHT, SRIGHT); break;
    case 7: e.qa_reset(); e.qa_nearly_done(); press(ACT); break;
  }
  e.qa_advance(1);
  const pre = document.createElement("pre");
  pre.id = "art";
  pre.textContent = cv.toDataURL("image/png");
  document.body.appendChild(pre);
})();
