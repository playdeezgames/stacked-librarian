#+build !js
package game

import "core:testing"

playing :: proc(seed: u32 = 0x5eed1e55) -> Game {
	g := new_game(seed)
	press(&g, .Action) // past the title
	return g
}

advance :: proc(g: ^Game, secs: f32) {
	for t: f32 = 0; t < secs; t += 1.0 / 60 {update(g, 1.0 / 60)}
}

face_dir :: proc(g: ^Game, dx, dz: int) {
	for _ in 0 ..< 4 {
		if DIR_DX[g.facing] == dx && DIR_DZ[g.facing] == dz {return}
		press(g, .Turn_Right)
	}
}

// Walks (with real commands) to a walkable cell next to station cell (sx, sz) and turns to face it.
go_face :: proc(t: ^testing.T, g: ^Game, sx, sz: int) -> bool {
	prev: [GRID_D][GRID_W]int
	seen: [GRID_D][GRID_W]bool
	queue: [GRID_W * GRID_D][2]int
	head, tail := 0, 0
	queue[tail] = {g.px, g.pz}
	tail += 1
	seen[g.pz][g.px] = true
	goal := [2]int{-1, -1}
	for head < tail {
		c := queue[head]
		head += 1
		if abs(c.x - sx) + abs(c.y - sz) == 1 {
			goal = c
			break
		}
		for d in Dir {
			nx, nz := c.x + DIR_DX[d], c.y + DIR_DZ[d]
			if !walkable(nx, nz) || seen[nz][nx] {continue}
			seen[nz][nx] = true
			prev[nz][nx] = c.y * GRID_W + c.x
			queue[tail] = {nx, nz}
			tail += 1
		}
	}
	if goal.x < 0 {
		testing.expectf(t, false, "no way to station at %d,%d", sx, sz)
		return false
	}
	path: [GRID_W * GRID_D][2]int
	n := 0
	for c := goal; c != {g.px, g.pz}; {
		path[n] = c
		n += 1
		p := prev[c.y][c.x]
		c = {p % GRID_W, p / GRID_W}
	}
	for i := n - 1; i >= 0; i -= 1 {
		face_dir(g, path[i].x - g.px, path[i].y - g.pz)
		press(g, .Forward)
	}
	face_dir(g, sx - g.px, sz - g.pz)
	fx, fz := faced(g)
	return fx == sx && fz == sz
}

go_boxes :: proc(t: ^testing.T, g: ^Game) {testing.expect(t, go_face(t, g, BOXES_X, BOXES_Z))}
go_camera :: proc(t: ^testing.T, g: ^Game) {testing.expect(t, go_face(t, g, CAMERA_X, CAMERA_Z))}
go_terminal :: proc(t: ^testing.T, g: ^Game, i: int) {testing.expect(t, go_face(t, g, TERM_X, TERM_Z0 + i))}

// The case a catalogued book goes in: its series' case, or the first standalone case with room.
go_case_for :: proc(t: ^testing.T, g: ^Game, book: int) {
	b := &g.books[book]
	if b.series >= 0 {
		testing.expect(t, go_face(t, g, int(b.series) + 1, 0))
		return
	}
	for c in 0 ..< STANDALONE_CASES {
		if case_count(g, c) < CASE_SLOTS {
			testing.expect(t, go_face(t, g, c + 1, GRID_D - 1))
			return
		}
	}
	testing.expect(t, false, "no standalone case with room")
}

// Shoots the book on the stand until it is read or found to have only a spine number; returns presses.
shoot_until_done :: proc(g: ^Game) -> int {
	n := 0
	for g.stand.stage == .New && n < 5 {
		press(g, .Action)
		n += 1
	}
	return n
}

@(test)
title_then_play :: proc(t: ^testing.T) {
	g := new_game()
	testing.expect_value(t, g.phase, Phase.Title)
	press(&g, .Forward) // any command starts, and is not also a step
	testing.expect_value(t, g.phase, Phase.Play)
	testing.expect_value(t, g.pz, START_Z)
}

@(test)
about_from_title_and_back :: proc(t: ^testing.T) {
	g := new_game()
	press(&g, .About)
	testing.expect_value(t, g.phase, Phase.About)
	press(&g, .Action)
	testing.expect_value(t, g.phase, Phase.Title)
}

@(test)
house_is_well_formed :: proc(t: ^testing.T) {
	for seed in ([4]u32{1, 2, 0x5eed1e55, 0xdeadbeef}) {
		g := new_game(seed)
		series_books := 0
		for s in 0 ..< SERIES {
			sr := &g.series[s]
			testing.expect(t, sr.length >= SERIES_MIN && sr.length <= SERIES_MAX)
			testing.expect(t, series_owned(sr) >= SERIES_OWNED_MIN)
			series_books += series_owned(sr)
			for o in 0 ..< s {
				a, b: [48]u8
				testing.expect(t, series_name(sr, a[:]) != series_name(&g.series[o], b[:]), "series names differ")
			}
		}
		testing.expect(t, HOUSE_BOOKS - series_books <= STANDALONE_CASES * CASE_SLOTS, "standalones fit their cases")
		// Every book is in the boxes exactly once.
		seen: [HOUSE_BOOKS]bool
		for i in g.order {
			testing.expect(t, !seen[i])
			seen[i] = true
		}
		// Each owned volume is exactly one book.
		for s in 0 ..< SERIES {
			for v in 0 ..< g.series[s].length {
				n := 0
				for &b in g.books {if int(b.series) == s && int(b.volume) == v + 1 {n += 1}}
				testing.expect_value(t, n, 1 if g.series[s].owned[v] else 0)
			}
		}
	}
}

@(test)
isbn_from_spine_number :: proc(t: ^testing.T) {
	// The Space Magicians, from the Media library note: 515-2393-75 gives 0-515-02393-?.
	b: Book
	b.prefix = 4 // 515
	b.title_no = 2393
	digits := [9]int{0, 5, 1, 5, 0, 2, 3, 9, 3}
	sum := 0
	for d, i in digits {sum += d * (10 - i)}
	want := (11 - sum % 11) % 11
	got := isbn_check(&b)
	testing.expect_value(t, got, 'X' if want == 10 else u8('0' + want))
	sb: [24]u8
	testing.expect_value(t, spine_number(&b, sb[:])[:8], "515-2393")
}

// Finds a book of kind still in the boxes and makes it the next one out.
next_of_kind :: proc(g: ^Game, k: Kind) -> int {
	for i in g.taken ..< HOUSE_BOOKS {
		if g.books[g.order[i]].kind == k {
			g.order[i], g.order[g.taken] = g.order[g.taken], g.order[i]
			return int(g.order[g.taken])
		}
	}
	return -1
}

@(test)
front_back_and_spine_shots :: proc(t: ^testing.T) {
	g := playing()
	want := [Kind]struct {
		presses: int,
		stage:   Stage,
	} {
		.Front = {1, .Read}, // shoot
		.Back  = {3, .Read}, // shoot, turn over, shoot
		.Spine = {3, .Spine}, // the same, and no ISBN on either side
	}
	for k in Kind {
		book := next_of_kind(&g, k)
		testing.expect(t, book >= 0)
		go_boxes(t, &g)
		press(&g, .Action)
		testing.expect_value(t, g.held, book)
		go_camera(t, &g)
		press(&g, .Action) // put it down
		testing.expect_value(t, g.stand.book, book)
		testing.expect_value(t, shoot_until_done(&g), want[k].presses)
		testing.expect_value(t, g.stand.stage, want[k].stage)
		press(&g, .Action) // take it
		testing.expect_value(t, g.held_stage, want[k].stage)
		testing.expect_value(t, g.stand.book, -1)
		go_boxes(t, &g)
		press(&g, .Action) // a read book does not go back in the box
		testing.expect_value(t, g.held, book)
		// Park it at the stand again so the hands are free for the next kind.
		go_camera(t, &g)
		press(&g, .Action)
		testing.expect_value(t, g.stand.book, book)
		g.stand.book = -1 // set aside
	}
}

@(test)
new_book_goes_back_on_top :: proc(t: ^testing.T) {
	g := playing()
	go_boxes(t, &g)
	first := int(g.order[0])
	press(&g, .Action)
	testing.expect_value(t, g.held, first)
	press(&g, .Action)
	testing.expect_value(t, g.held, -1)
	testing.expect_value(t, g.taken, 0)
	press(&g, .Action)
	testing.expect_value(t, g.held, first)
}

@(test)
camera_refuses_unshot_book_at_terminal :: proc(t: ^testing.T) {
	g := playing()
	go_boxes(t, &g)
	press(&g, .Action)
	go_terminal(t, &g, 0)
	press(&g, .Action)
	testing.expect_value(t, g.terms[0].state, Term_State.Empty)
	testing.expect(t, g.held >= 0)
}

@(test)
spine_book_takes_steps_then_a_long_computation :: proc(t: ^testing.T) {
	g := playing()
	book := next_of_kind(&g, .Spine)
	go_boxes(t, &g)
	press(&g, .Action)
	go_camera(t, &g)
	press(&g, .Action)
	shoot_until_done(&g)
	press(&g, .Action)
	go_terminal(t, &g, 1)
	press(&g, .Action)
	testing.expect_value(t, g.terms[1].state, Term_State.Steps)
	for i in 0 ..< SPINE_STEPS {
		testing.expect_value(t, g.terms[1].steps, i)
		press(&g, .Action)
	}
	testing.expect_value(t, g.terms[1].state, Term_State.Running)
	advance(&g, SPINE_SECONDS - 1)
	testing.expect_value(t, g.terms[1].state, Term_State.Running)
	advance(&g, 1.1)
	testing.expect_value(t, g.terms[1].state, Term_State.Found)
	press(&g, .Action)
	testing.expect_value(t, g.held, book)
	testing.expect_value(t, g.held_stage, Stage.Catalogued)
}

@(test)
lookups_run_side_by_side :: proc(t: ^testing.T) {
	g := playing()
	for i in 0 ..< 2 {
		next_of_kind(&g, .Front)
		go_boxes(t, &g)
		press(&g, .Action)
		go_camera(t, &g)
		press(&g, .Action)
		shoot_until_done(&g)
		press(&g, .Action)
		go_terminal(t, &g, i)
		press(&g, .Action) // into the tray
		press(&g, .Action) // look it up
		testing.expect_value(t, g.terms[i].state, Term_State.Running)
	}
	testing.expect_value(t, g.terms[0].state, Term_State.Running) // still going while the second one started
	advance(&g, LOOKUP_SECONDS + 0.1)
	testing.expect_value(t, g.terms[0].state, Term_State.Found)
	testing.expect_value(t, g.terms[1].state, Term_State.Found)
}

@(test)
series_books_only_go_in_their_case :: proc(t: ^testing.T) {
	g := playing()
	// A series book, catalogued, in the hands.
	book := -1
	for i in 0 ..< HOUSE_BOOKS {if g.books[i].series >= 0 {book = i; break}}
	g.held, g.held_stage = book, .Catalogued
	s := int(g.books[book].series)
	other := (s + 1) % SERIES
	testing.expect(t, go_face(t, &g, other + 1, 0))
	press(&g, .Action)
	testing.expect_value(t, g.held, book)
	testing.expect(t, go_face(t, &g, 1, GRID_D - 1)) // a standalone case
	press(&g, .Action)
	testing.expect_value(t, g.held, book)
	testing.expect(t, go_face(t, &g, s + 1, 0))
	press(&g, .Action)
	testing.expect_value(t, g.held, -1)
	testing.expect(t, g.series[s].shelved[g.books[book].volume - 1])
	testing.expect_value(t, g.shelved, 1)
}

// The scripted player: catalogues a whole house through real commands, keeping every terminal busy (it
// fetches and shoots the next book while lookups run), and reaches the end card.
@(test)
scripted_player_catalogues_a_house :: proc(t: ^testing.T) {
	g := playing(0xc0ffee)
	for guard := 0; g.phase == .Play && guard < 2000; guard += 1 {
		// Collect finished books first and shelve them.
		took := false
		for i in 0 ..< TERMINALS {
			if g.terms[i].state == .Found && g.held < 0 {
				go_terminal(t, &g, i)
				press(&g, .Action)
				book := g.held
				go_case_for(t, &g, book)
				press(&g, .Action)
				testing.expect_value(t, g.held, -1)
				took = true
			}
		}
		if took {continue}
		free := -1
		for i in 0 ..< TERMINALS {if g.terms[i].state == .Empty {free = i; break}}
		if free >= 0 && g.taken < HOUSE_BOOKS {
			go_boxes(t, &g)
			press(&g, .Action)
			go_camera(t, &g)
			press(&g, .Action)
			shoot_until_done(&g)
			press(&g, .Action)
			go_terminal(t, &g, free)
			press(&g, .Action)
			for g.terms[free].state == .Ready || g.terms[free].state == .Steps {press(&g, .Action)}
			testing.expect_value(t, g.terms[free].state, Term_State.Running)
			advance(&g, 2) // the walk takes a while
			continue
		}
		advance(&g, 1) // every terminal busy, or the boxes empty: wait
	}
	testing.expect_value(t, g.phase, Phase.Done)
	testing.expect_value(t, g.shelved, HOUSE_BOOKS)
	testing.expect_value(t, g.houses, 1)
	testing.expect(t, g.best > 0)
	for s in 0 ..< SERIES {
		sr := &g.series[s]
		for v in 0 ..< sr.length {testing.expect_value(t, sr.shelved[v], sr.owned[v])}
	}
	// The end card's Action starts the next house; the best time stays.
	best := g.best
	press(&g, .Action)
	testing.expect_value(t, g.phase, Phase.Play)
	testing.expect_value(t, g.shelved, 0)
	testing.expect_value(t, g.best, best)
}
