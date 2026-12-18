# Stacked Librarian of SPLORR!! — design record

Started December 18, 2026. A game in VHS Bootlegger of SPLORR!!'s visual style about cataloguing a house's
books, after the user's book scanning for the Media library that week. The user's decisions are separated
from the agent's provisional choices; record any new rule here with its date.

## The user's decisions (December 18, 2026)

- Title: "Stacked Librarian of SPLORR!!" (stream chat suggested a ruder one; the user settled on this).
- Visual style and controls: the same as VHS Bootlegger (first-person wireframe grid room, four facings,
  carry one thing, one action button).
- The loop follows the real cataloguing steps, **plus a turn-over step** (the ISBN on the back) and old books
  with only a spine number.
- Series: **shelve by series**, in order; a series' shelf shows gaps for missing volumes.
- **Tedium first**: no cash or upgrades yet. The user adds the incremental layer later, feature by feature.
- Titles and authors are **made up**; nothing from the real catalogue goes into the game.
- Timed steps (work while they run): **the lookup** and **working out an old ISBN**.
- **One house, then done**: a fixed number of boxes and an end card. When the game goes incremental, the end
  of a house is the prestige point.
- Old books: **extra presses** at the terminal (split off the prefix, pad the title number to five digits,
  work out the check digit), each a visible step, then the longer timer.

## Provisional choices (the agent's, December 18, 2026; confirm with the user)

- A 7 by 6 room. North wall: five series bookcases. South wall: five standalone bookcases. West wall: the
  book boxes and the camera stand. East wall: three terminals.
- A house is 6 boxes of 12 books (72). Five series of 4 to 10 volumes; each volume is owned with a 70%
  chance, at least 3 per series; the rest of the 72 are standalones.
- Bookcases hold two rows of six. A series' volumes take their numbered slots, top row first; slots for
  volumes the house does not own show as dashed gaps. Standalones go in the first free slot of the faced case.
- A series' books share its cover colour, and its case's sign is that colour; standalones use other colours.
- Where the ISBN is: about 5 in 8 on the front, 1 in 4 on the back, 1 in 8 only a spine number. A barcode is
  drawn where the ISBN is.
- At the camera stand: put the book down front up; press to shoot. No ISBN on the front: press to turn it over
  (a 0.35 s flip), press to shoot the back. No ISBN on either side: a spine-number book. Then press to take it.
- At a terminal: put the shot book in the tray, press to look it up (8 s). A spine-number book takes three
  presses first, then 20 s. Terminals run side by side. Press to take the catalogued book.
- New books can go back on top of the box; read books can go back on the stand. Shelved books stay shelved.
- The end card: books shelved and the time, whole series and missing volumes, the best time and houses
  catalogued. Space or a click starts the next house.
- The whole house is saved in `localStorage` every second while playing.
- Music: an 8-bar Web Audio loop like Bootlegger's (C Am F G C Am Dm G at 92 bpm), M toggles it.
