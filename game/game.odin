// Rules and state for Stacked Librarian of SPLORR!!. No browser imports: tested natively.
package game

import "core:fmt"

// The library is a grid of cells seen from above; x runs east, z runs south. Stations (the book boxes,
// the camera stand, the terminals, the bookcases) stand in cells along the walls and block walking. The
// player faces a station and presses the action button; what it does depends on what is in their hands.
GRID_W :: 7
GRID_D :: 6

START_X :: 3
START_Z :: 3

// One house (the user, December 18, 2026: "one house, then done"). The sizes are provisional.
BOXES :: 6
BOX_BOOKS :: 12
HOUSE_BOOKS :: BOXES * BOX_BOOKS
SERIES :: 5 // series bookcases, one per series, on the north wall
SERIES_MIN :: 4 // volumes a series has, owned or not
SERIES_MAX :: 10
SERIES_OWNED_MIN :: 3
STANDALONE_CASES :: 5 // on the south wall
CASE_ROWS :: 2
CASE_COLS :: 6
CASE_SLOTS :: CASE_ROWS * CASE_COLS
TERMINALS :: 3

// Timed steps (the user's picks, December 18, 2026): the lookup and working out an old ISBN.
LOOKUP_SECONDS :: 8
SPINE_SECONDS :: 20
SPINE_STEPS :: 3 // presses before the computation: the prefix, the padding, the check digit

Station :: enum u8 {
	None,
	Boxes,
	Camera,
	Terminal,
	Series_Case,
	Standalone_Case,
}

// A station in a cell, with which terminal or bookcase it is.
Spot :: struct {
	st:  Station,
	idx: int,
}

Dir :: enum u8 {
	North,
	East,
	South,
	West,
}

DIR_DX := [Dir]int {
	.North = 0,
	.East  = 1,
	.South = 0,
	.West  = -1,
}
DIR_DZ := [Dir]int {
	.North = -1,
	.East  = 0,
	.South = 1,
	.West  = 0,
}

Phase :: enum u8 {
	Title,
	Play,
	About,
	Done, // the house is catalogued: the end card
}

Command :: enum u8 {
	Forward,
	Back,
	Turn_Left,
	Turn_Right,
	Strafe_Left,
	Strafe_Right,
	Action,
	About, // opens the About screen from the title; nothing in play
}

// Where a book's ISBN is (the user, December 18, 2026: a turn-over step, and old books with only a
// spine number).
Kind :: enum u8 {
	Front,
	Back,
	Spine,
}

// How far a book has got.
Stage :: enum u8 {
	New, // out of the box
	Read, // its ISBN shot at the camera stand
	Spine, // shot both sides: only a spine number
	Catalogued, // looked up at a terminal: its series and volume, or standalone
}

// Order matches SOUNDS in web/index.html.
Sound :: enum u8 {
	Step,
	Bump,
	Pick,
	Drop,
	Shutter,
	Flip,
	Key,
	Found,
	Shelve,
	Box, // a box emptied, the next one opened
	House, // the house catalogued
}

Book :: struct {
	series:   i8, // -1 for a standalone
	volume:   u8, // from 1
	kind:     Kind,
	colour:   u8,
	pattern:  u8,
	w:        [2]u8, // title words
	place:    u8,
	author:   [2]u8,
	prefix:   u8, // spine-number books: the publisher prefix, title number and price
	title_no: u16,
	price:    u8,
}

Series :: struct {
	pattern: u8,
	w:       [2]u8,
	place:   u8,
	author:  [2]u8,
	colour:  u8,
	length:  int,
	owned:   [SERIES_MAX]bool,
	shelved: [SERIES_MAX]bool,
}

// The camera stand holds one book.
Stand :: struct {
	book:       int, // -1 when empty
	back_up:    bool,
	front_shot: bool, // the front was shot and showed no ISBN
	stage:      Stage,
	flips:      int, // counts for the drawing: a flip or a shot to show
	shots:      int,
}

Term_State :: enum u8 {
	Empty,
	Ready, // a read book in the tray: press to look it up
	Steps, // a spine-number book: steps of SPINE_STEPS done
	Running,
	Found,
}

Terminal :: struct {
	book:  int,
	state: Term_State,
	steps: int,
	t:     f32, // seconds left while running
	len:   f32,
}

SAVE_VERSION :: 1

Game :: struct {
	version:     int,
	seed:        u32, // the house's seed; the next house uses the generator where it left off
	rng:         u32,
	px, pz:      int,
	facing:      Dir,
	phase:       Phase,
	held:        int, // a book index, -1 for empty hands
	held_stage:  Stage,
	books:       [HOUSE_BOOKS]Book,
	order:       [HOUSE_BOOKS]u8, // the boxes' books, in the order they come out
	taken:       int, // books taken out of the boxes
	series:      [SERIES]Series,
	stand:       Stand,
	terms:       [TERMINALS]Terminal,
	standalone:  [STANDALONE_CASES][CASE_SLOTS]u8, // book index + 1, 0 for an empty slot
	shelved:     int,
	time:        f32,
	best:        f32, // the best time for a house, 0 when none yet
	houses:      int, // houses catalogued
	message:     string,
	message_t:   f32,
	msg_buf:     [96]u8,
	desc_buf:    [128]u8,
	sounds:      [8]Sound,
	sound_count: int,
}

// --- Made-up books (the user, December 18, 2026: nothing from the real catalogue) -------------

ADJ := [16]string{"Copper", "Silent", "Ninth", "Hollow", "Crimson", "Winter", "Last", "Hidden", "Iron", "Paper", "Sleeping", "Broken", "Golden", "Lonely", "Burning", "Distant"}
NOUN := [16]string{"Lantern", "Tide", "Garden", "Clock", "Harbor", "Crown", "Mirror", "Orchard", "Bridge", "Signal", "Window", "Engine", "Raven", "Tower", "Ledger", "Comet"}
PLACE := [8]string{"Marrowby", "Eastfen", "Kettleby", "Dunmore", "Halloway", "Brightwater", "Sablehurst", "Greywick"}
FIRST := [16]string{"Ada", "Bram", "Clara", "Dorian", "Edith", "Felix", "Greta", "Hugo", "Iris", "Jonah", "Lena", "Milo", "Nora", "Otto", "Pia", "Rufus"}
LAST := [16]string{"Marsh", "Quill", "Thorne", "Fairley", "Ashdown", "Penrose", "Vale", "Hartley", "Crane", "Bellamy", "Wren", "Moss", "Kettering", "Oakes", "Pike", "Sutter"}
PREFIXES := [6]int{425, 441, 445, 451, 515, 553}
COLOURS :: 8 // cover colours; the page picks them

TITLE_PATTERNS :: 4
SERIES_PATTERNS :: 3

title :: proc(b: ^Book, buf: []u8) -> string {
	switch b.pattern {
	case 0:
		return fmt.bprintf(buf, "The %s %s", ADJ[b.w[0]], NOUN[b.w[1]])
	case 1:
		return fmt.bprintf(buf, "The %s of %s", NOUN[b.w[1]], PLACE[b.place])
	case 2:
		return fmt.bprintf(buf, "A %s in %s", NOUN[b.w[1]], PLACE[b.place])
	}
	return fmt.bprintf(buf, "%s and %s", NOUN[b.w[0]], NOUN[b.w[1]])
}

series_name :: proc(s: ^Series, buf: []u8) -> string {
	switch s.pattern {
	case 0:
		return fmt.bprintf(buf, "The %s %s", ADJ[s.w[0]], NOUN[s.w[1]])
	case 1:
		return fmt.bprintf(buf, "%s Chronicles", PLACE[s.place])
	}
	return fmt.bprintf(buf, "Tales of %s", PLACE[s.place])
}

author :: proc(a: [2]u8, buf: []u8) -> string {return fmt.bprintf(buf, "%s %s", FIRST[a[0]], LAST[a[1]])}

// The spine number as printed: prefix, title number, price ("515-2393-75").
spine_number :: proc(b: ^Book, buf: []u8) -> string {
	return fmt.bprintf(buf, "%d-%d-%d", PREFIXES[b.prefix], b.title_no, b.price)
}

// The ISBN-10 worked out from a spine number: a 0, the prefix, the title number padded to five digits,
// then the check digit (the method in the BOK's Media library note, December 17, 2026).
isbn_check :: proc(b: ^Book) -> u8 {
	digits: [9]int
	p := PREFIXES[b.prefix]
	n := int(b.title_no)
	digits[0] = 0
	digits[1], digits[2], digits[3] = p / 100, p / 10 % 10, p % 10
	for i in 0 ..< 5 {
		digits[8 - i] = n % 10
		n /= 10
	}
	sum := 0
	for d, i in digits {sum += d * (10 - i)}
	c := (11 - sum % 11) % 11
	return 'X' if c == 10 else u8('0' + c)
}

// --- Random numbers (xorshift32) --------------------------------------------------------------

rand :: proc(g: ^Game, n: int) -> int {
	x := g.rng
	x ~= x << 13
	x ~= x >> 17
	x ~= x << 5
	g.rng = x
	return int(x % u32(n))
}

// --- The house --------------------------------------------------------------------------------

new_game :: proc(seed: u32 = 0x5eed1e55) -> Game {
	g: Game
	g.version = SAVE_VERSION
	g.rng = seed if seed != 0 else 1
	new_house(&g)
	g.phase = .Title
	return g
}

// A fresh house: new series, new books, new boxes. The best time and the count of houses are kept.
new_house :: proc(g: ^Game) {
	g.seed = g.rng
	g.books = {}
	g.series = {}
	// Five series with different names and colours.
	for s in 0 ..< SERIES {
		sr := &g.series[s]
		for {
			sr.pattern = u8(rand(g, SERIES_PATTERNS))
			sr.w = {u8(rand(g, len(ADJ))), u8(rand(g, len(NOUN)))}
			sr.place = u8(rand(g, len(PLACE)))
			clash := false
			for o in 0 ..< s {
				a, b: [48]u8
				if series_name(sr, a[:]) == series_name(&g.series[o], b[:]) {clash = true}
			}
			if !clash {break}
		}
		sr.author = {u8(rand(g, len(FIRST))), u8(rand(g, len(LAST)))}
		sr.colour = u8(s % COLOURS)
		sr.length = SERIES_MIN + rand(g, SERIES_MAX - SERIES_MIN + 1)
		owned := 0
		for v in 0 ..< sr.length {
			sr.owned[v] = rand(g, 10) < 7
			if sr.owned[v] {owned += 1}
		}
		for owned < SERIES_OWNED_MIN {
			v := rand(g, sr.length)
			if !sr.owned[v] {
				sr.owned[v] = true
				owned += 1
			}
		}
	}
	n := 0
	for s in 0 ..< SERIES {
		sr := &g.series[s]
		for v in 0 ..< sr.length {
			if !sr.owned[v] {continue}
			g.books[n] = make_book(g, i8(s), u8(v + 1), sr.author, sr.colour)
			n += 1
		}
	}
	for n < HOUSE_BOOKS {
		g.books[n] = make_book(g, -1, 0, {u8(rand(g, len(FIRST))), u8(rand(g, len(LAST)))}, u8(SERIES + rand(g, COLOURS - SERIES)))
		n += 1
	}
	for i in 0 ..< HOUSE_BOOKS {g.order[i] = u8(i)}
	for i := HOUSE_BOOKS - 1; i > 0; i -= 1 {
		j := rand(g, i + 1)
		g.order[i], g.order[j] = g.order[j], g.order[i]
	}
	g.taken = 0
	g.standalone = {}
	g.shelved = 0
	g.stand = {book = -1}
	for &t in g.terms {t = {book = -1}}
	g.px, g.pz, g.facing = START_X, START_Z, .North
	g.held, g.held_stage = -1, .New
	g.time = 0
	g.message, g.message_t = "", 0
	g.phase = .Play
}

// A series' books share its colour (a series' matching covers); standalones take the other colours.
make_book :: proc(g: ^Game, series: i8, volume: u8, a: [2]u8, colour: u8) -> Book {
	b: Book
	b.series, b.volume, b.author, b.colour = series, volume, a, colour
	b.pattern = u8(rand(g, TITLE_PATTERNS))
	b.w = {u8(rand(g, len(ADJ))), u8(rand(g, len(NOUN)))}
	if b.pattern == 3 && b.w[0] == b.w[1] {b.w[0] = (b.w[1] + 1) % len(NOUN)}
	b.place = u8(rand(g, len(PLACE)))
	// About 5 in 8 show the ISBN on the front, 1 in 4 on the back, 1 in 8 only a spine number.
	switch r := rand(g, 8); {
	case r < 5:
		b.kind = .Front
	case r < 7:
		b.kind = .Back
	case:
		b.kind = .Spine
	}
	b.prefix = u8(rand(g, len(PREFIXES)))
	b.title_no = u16(1000 + rand(g, 9000))
	b.price = u8(50 + 5 * rand(g, 30))
	return b
}

// --- The room ---------------------------------------------------------------------------------
// North wall: the series bookcases. South wall: the standalone bookcases. West wall: the book boxes
// and the camera stand. East wall: the terminals.

BOXES_X, BOXES_Z :: 0, 1
CAMERA_X, CAMERA_Z :: 0, 3
TERM_X :: GRID_W - 1
TERM_Z0 :: 1

spot_at :: proc(x, z: int) -> Spot {
	switch {
	case x == BOXES_X && z == BOXES_Z:
		return {.Boxes, 0}
	case x == CAMERA_X && z == CAMERA_Z:
		return {.Camera, 0}
	case x == TERM_X && z >= TERM_Z0 && z < TERM_Z0 + TERMINALS:
		return {.Terminal, z - TERM_Z0}
	case z == 0 && x >= 1 && x <= SERIES:
		return {.Series_Case, x - 1}
	case z == GRID_D - 1 && x >= 1 && x <= STANDALONE_CASES:
		return {.Standalone_Case, x - 1}
	}
	return {}
}

in_room :: proc(x, z: int) -> bool {return x >= 0 && x < GRID_W && z >= 0 && z < GRID_D}

walkable :: proc(x, z: int) -> bool {return in_room(x, z) && spot_at(x, z).st == .None}

faced :: proc(g: ^Game) -> (x, z: int) {
	return g.px + DIR_DX[g.facing], g.pz + DIR_DZ[g.facing]
}

faced_spot :: proc(g: ^Game) -> Spot {
	x, z := faced(g)
	return spot_at(x, z)
}

// Which box is open (0 based) and how many books are left in it; BOXES when every box is empty.
open_box :: proc(g: ^Game) -> (box, left: int) {
	if g.taken >= HOUSE_BOOKS {return BOXES, 0}
	return g.taken / BOX_BOOKS, BOX_BOOKS - g.taken % BOX_BOOKS
}

series_complete :: proc(s: ^Series) -> bool {
	for v in 0 ..< s.length {if !s.owned[v] {return false}}
	return true
}

series_shelved :: proc(s: ^Series) -> int {
	n := 0
	for v in 0 ..< s.length {if s.shelved[v] {n += 1}}
	return n
}

series_owned :: proc(s: ^Series) -> int {
	n := 0
	for v in 0 ..< s.length {if s.owned[v] {n += 1}}
	return n
}

case_count :: proc(g: ^Game, c: int) -> int {
	n := 0
	for b in g.standalone[c] {if b != 0 {n += 1}}
	return n
}

// --- Messages and sounds ----------------------------------------------------------------------

say :: proc(g: ^Game, text: string) {
	g.message = text
	g.message_t = 2.5
}

sayf :: proc(g: ^Game, format: string, args: ..any) {
	say(g, fmt.bprintf(g.msg_buf[:], format, ..args))
}

play :: proc(g: ^Game, s: Sound) {
	if g.sound_count < len(g.sounds) {
		g.sounds[g.sound_count] = s
		g.sound_count += 1
	}
}

refuse :: proc(g: ^Game, text: string) {
	play(g, .Bump)
	say(g, text)
}

take_sounds :: proc(g: ^Game) -> []Sound {
	n := g.sound_count
	g.sound_count = 0
	return g.sounds[:n]
}

STATION_NAMES := [Station]string {
	.None            = "",
	.Boxes           = "The book boxes.",
	.Camera          = "The camera stand.",
	.Terminal        = "A terminal.",
	.Series_Case     = "A series bookcase.",
	.Standalone_Case = "A bookcase.",
}

// --- Commands ---------------------------------------------------------------------------------

turn :: proc(d: Dir, by: int) -> Dir {
	return Dir((int(d) + by + 4) % 4)
}

step_toward :: proc(g: ^Game, d: Dir) {
	nx, nz := g.px + DIR_DX[d], g.pz + DIR_DZ[d]
	if walkable(nx, nz) {
		g.px, g.pz = nx, nz
		play(g, .Step)
		return
	}
	if in_room(nx, nz) {refuse(g, STATION_NAMES[spot_at(nx, nz).st])} else {refuse(g, "A wall.")}
}

press :: proc(g: ^Game, cmd: Command) {
	switch g.phase {
	case .Title:
		// About opens the credits; any other key, click or button starts.
		g.phase = .About if cmd == .About else .Play
		return
	case .About:
		g.phase = .Title
		return
	case .Done:
		if cmd == .Action {new_house(g)}
		return
	case .Play:
	}
	switch cmd {
	case .Forward:
		step_toward(g, g.facing)
	case .Back:
		step_toward(g, turn(g.facing, 2))
	case .Turn_Left:
		g.facing = turn(g.facing, -1)
	case .Turn_Right:
		g.facing = turn(g.facing, 1)
	case .Strafe_Left:
		step_toward(g, turn(g.facing, -1))
	case .Strafe_Right:
		step_toward(g, turn(g.facing, 1))
	case .Action:
		action(g)
	case .About:
	}
}

action :: proc(g: ^Game) {
	sp := faced_spot(g)
	switch sp.st {
	case .None:
		x, z := faced(g)
		if in_room(x, z) {refuse(g, "Nothing there.")} else {refuse(g, "A wall.")}
	case .Boxes:
		boxes(g)
	case .Camera:
		camera(g)
	case .Terminal:
		terminal(g, sp.idx)
	case .Series_Case:
		series_case(g, sp.idx)
	case .Standalone_Case:
		standalone_case(g, sp.idx)
	}
}

// Empty hands take the next book; a new book goes back on top.
boxes :: proc(g: ^Game) {
	if g.held < 0 {
		if g.taken >= HOUSE_BOOKS {
			refuse(g, "The boxes are empty.")
			return
		}
		g.held, g.held_stage = int(g.order[g.taken]), .New
		g.taken += 1
		play(g, .Pick)
		if g.taken % BOX_BOOKS == 0 && g.taken < HOUSE_BOOKS {
			play(g, .Box)
			sayf(g, "Box %d is empty. Box %d of %d opened.", g.taken / BOX_BOOKS, g.taken / BOX_BOOKS + 1, BOXES)
		}
		return
	}
	if g.held_stage != .New {
		refuse(g, "Only new books go back in the box.")
		return
	}
	// Back on top: wherever it came from in the order, it is now the next one out.
	for i in 0 ..< g.taken {
		if int(g.order[i]) == g.held {
			g.order[i], g.order[g.taken - 1] = g.order[g.taken - 1], g.order[i]
			break
		}
	}
	g.taken -= 1
	g.held = -1
	play(g, .Drop)
}

camera :: proc(g: ^Game) {
	s := &g.stand
	if s.book < 0 {
		if g.held < 0 {
			refuse(g, "Put a book on the stand to shoot it.")
			return
		}
		if g.held_stage == .Catalogued {
			refuse(g, "It's catalogued already. Shelve it.")
			return
		}
		s^ = {book = g.held, stage = g.held_stage, flips = s.flips, shots = s.shots}
		g.held = -1
		play(g, .Drop)
		return
	}
	if g.held >= 0 {
		refuse(g, "The stand takes one book at a time.")
		return
	}
	if s.stage != .New {
		g.held, g.held_stage = s.book, s.stage
		s.book = -1
		play(g, .Pick)
		return
	}
	b := &g.books[s.book]
	switch {
	case !s.back_up && !s.front_shot:
		s.shots += 1
		play(g, .Shutter)
		if b.kind == .Front {
			s.stage = .Read
			say(g, "ISBN read from the front.")
		} else {
			s.front_shot = true
			say(g, "No ISBN on the front.")
		}
	case !s.back_up:
		s.back_up = true
		s.flips += 1
		play(g, .Flip)
	case:
		s.shots += 1
		play(g, .Shutter)
		if b.kind == .Back {
			s.stage = .Read
			say(g, "ISBN read from the back.")
		} else {
			s.stage = .Spine
			say(g, "No ISBN anywhere: only a spine number.")
		}
	}
}

terminal :: proc(g: ^Game, i: int) {
	t := &g.terms[i]
	switch t.state {
	case .Empty:
		if g.held < 0 {
			refuse(g, "Put a shot book here to look it up.")
			return
		}
		switch g.held_stage {
		case .New:
			refuse(g, "Shoot it at the camera stand first.")
			return
		case .Catalogued:
			refuse(g, "It's catalogued already. Shelve it.")
			return
		case .Read:
			t^ = {book = g.held, state = .Ready}
		case .Spine:
			t^ = {book = g.held, state = .Steps}
		}
		g.held = -1
		play(g, .Drop)
	case .Ready:
		if g.held >= 0 {
			refuse(g, "Hands free to type.")
			return
		}
		t.state, t.t, t.len = .Running, LOOKUP_SECONDS, LOOKUP_SECONDS
		play(g, .Key)
	case .Steps:
		if g.held >= 0 {
			refuse(g, "Hands free to type.")
			return
		}
		t.steps += 1
		play(g, .Key)
		if t.steps >= SPINE_STEPS {t.state, t.t, t.len = .Running, SPINE_SECONDS, SPINE_SECONDS}
	case .Running:
		sayf(g, "Still working: %ds.", int(t.t + 0.99))
		play(g, .Bump)
	case .Found:
		if g.held >= 0 {
			refuse(g, "Hands full.")
			return
		}
		g.held, g.held_stage = t.book, .Catalogued
		t^ = {book = -1}
		play(g, .Pick)
	}
}

// Whether the hands hold a catalogued book; refuses otherwise.
catalogued_in_hand :: proc(g: ^Game) -> bool {
	switch {
	case g.held < 0:
		refuse(g, "Bring a catalogued book.")
	case g.held_stage != .Catalogued:
		refuse(g, "Catalogue it first: camera stand, then a terminal.")
	case:
		return true
	}
	return false
}

series_case :: proc(g: ^Game, s: int) {
	if !catalogued_in_hand(g) {return}
	b := &g.books[g.held]
	if int(b.series) != s {
		if b.series < 0 {
			refuse(g, "A standalone: the south wall.")
		} else {
			n: [48]u8
			sayf(g, "Not this case: %s #%d.", series_name(&g.series[b.series], n[:]), b.volume)
			play(g, .Bump)
		}
		return
	}
	g.series[s].shelved[b.volume - 1] = true
	shelve(g)
	sr := &g.series[s]
	if series_shelved(sr) == series_owned(sr) {
		n: [48]u8
		if series_complete(sr) {sayf(g, "%s: the whole series!", series_name(sr, n[:]))} else {sayf(g, "%s: all you have of it.", series_name(sr, n[:]))}
	}
}

standalone_case :: proc(g: ^Game, c: int) {
	if !catalogued_in_hand(g) {return}
	if g.books[g.held].series >= 0 {
		refuse(g, "Part of a series: the north wall.")
		return
	}
	for &slot in g.standalone[c] {
		if slot == 0 {
			slot = u8(g.held + 1)
			shelve(g)
			return
		}
	}
	refuse(g, "This case is full.")
}

shelve :: proc(g: ^Game) {
	g.held = -1
	g.shelved += 1
	play(g, .Shelve)
	if g.shelved == HOUSE_BOOKS {
		g.phase = .Done
		g.houses += 1
		if g.best == 0 || g.time < g.best {g.best = g.time}
		play(g, .House)
	}
}

update :: proc(g: ^Game, dt: f32) {
	if g.message_t > 0 {
		g.message_t -= dt
		if g.message_t <= 0 {g.message = ""}
	}
	if g.phase != .Play {return}
	g.time += dt
	for &t, i in g.terms {
		if t.state != .Running {continue}
		t.t -= dt
		if t.t <= 0 {
			t.state, t.t = .Found, 0
			play(g, .Found)
			sayf(g, "Terminal %d: found it.", i + 1)
		}
	}
}

// --- Words for the HUD ------------------------------------------------------------------------

// What the hands carry, short, for the HUD.
held_text :: proc(g: ^Game, buf: []u8) -> string {
	if g.held < 0 {return ""}
	b := &g.books[g.held]
	switch g.held_stage {
	case .New:
		return "a new book"
	case .Read:
		return "a book, ISBN read"
	case .Spine:
		return "a spine-number book"
	case .Catalogued:
	}
	if b.series < 0 {return "a standalone"}
	n: [48]u8
	return fmt.bprintf(buf, "%s #%d", series_name(&g.series[b.series], n[:]), b.volume)
}

// The bottom line: what is faced and what pressing does.
describe :: proc(g: ^Game) -> string {
	sp := faced_spot(g)
	b := g.desc_buf[:]
	tb: [48]u8
	switch sp.st {
	case .None:
		return ""
	case .Boxes:
		box, left := open_box(g)
		if box >= BOXES {return "The book boxes, all empty."}
		if g.held < 0 {return fmt.bprintf(b, "Box %d of %d, %d left. Press: take a book.", box + 1, BOXES, left)}
		if g.held_stage == .New {return fmt.bprintf(b, "Box %d of %d, %d left. Press: put it back.", box + 1, BOXES, left)}
		return fmt.bprintf(b, "Box %d of %d, %d left.", box + 1, BOXES, left)
	case .Camera:
		s := &g.stand
		if s.book < 0 {
			if g.held >= 0 && g.held_stage != .Catalogued {return "The camera stand. Press: put the book down."}
			return "The camera stand, empty."
		}
		t := title(&g.books[s.book], tb[:])
		switch s.stage {
		case .Read:
			return fmt.bprintf(b, "\"%s\": ISBN read. Press: take it.", t)
		case .Spine:
			return fmt.bprintf(b, "\"%s\": spine number only. Press: take it.", t)
		case .New, .Catalogued:
		}
		if !s.back_up && !s.front_shot {return fmt.bprintf(b, "\"%s\", front up. Press: shoot.", t)}
		if !s.back_up {return "No ISBN on the front. Press: turn it over."}
		return fmt.bprintf(b, "\"%s\", back up. Press: shoot.", t)
	case .Terminal:
		t := &g.terms[sp.idx]
		switch t.state {
		case .Empty:
			if g.held >= 0 && (g.held_stage == .Read || g.held_stage == .Spine) {return fmt.bprintf(b, "Terminal %d. Press: put the book in the tray.", sp.idx + 1)}
			return fmt.bprintf(b, "Terminal %d, free.", sp.idx + 1)
		case .Ready:
			return fmt.bprintf(b, "\"%s\". Press: look it up.", title(&g.books[t.book], tb[:]))
		case .Steps:
			bk := &g.books[t.book]
			p := PREFIXES[bk.prefix]
			switch t.steps {
			case 0:
				sn: [24]u8
				return fmt.bprintf(b, "Spine: %s. Press: split off the prefix.", spine_number(bk, sn[:]))
			case 1:
				return fmt.bprintf(b, "Prefix %d, title %d. Press: pad to five digits.", p, bk.title_no)
			}
			return fmt.bprintf(b, "0-%d-%05d-?. Press: work out the check digit.", p, bk.title_no)
		case .Running:
			if g.books[t.book].kind == .Spine {
				bk := &g.books[t.book]
				return fmt.bprintf(b, "0-%d-%05d-%c: looking it up, %ds.", PREFIXES[bk.prefix], bk.title_no, rune(isbn_check(bk)), int(t.t + 0.99))
			}
			return fmt.bprintf(b, "Looking it up: %ds.", int(t.t + 0.99))
		case .Found:
			bk := &g.books[t.book]
			if bk.series < 0 {return "Found: a standalone. Press: take it."}
			return fmt.bprintf(b, "Found: %s #%d. Press: take it.", series_name(&g.series[bk.series], tb[:]), bk.volume)
		}
	case .Series_Case:
		sr := &g.series[sp.idx]
		return fmt.bprintf(b, "%s (%s), %d vols: %d shelved.", series_name(sr, tb[:]), LAST[sr.author[1]], sr.length, series_shelved(sr))
	case .Standalone_Case:
		return fmt.bprintf(b, "Standalones: %d of %d slots filled.", case_count(g, sp.idx), CASE_SLOTS)
	}
	return ""
}

// --- Saving -----------------------------------------------------------------------------------

save_ok :: proc(g: ^Game, n: int) -> bool {
	return n == size_of(Game) && g.version == SAVE_VERSION
}

// After a save is read back: what can't be trusted across a reload is cleared.
loaded :: proc(g: ^Game) {
	g.message, g.message_t = "", 0
	g.sound_count = 0
	if g.phase != .Done {g.phase = .Title}
}
