// Browser layer: wireframe 3D drawing (VHS Bootlegger's renderer and look, from Load the Truck), sounds,
// saving and input routing. Rules and state live in package game.
#+build js
package main

import "base:runtime"
import "core:fmt"
import "core:math"
import "sl:game"

foreign import canvas "canvas"
@(default_calling_convention = "contextless")
foreign canvas {
	// rgb is 0xRRGGBB; coordinates are logical pixels, y down.
	clear_screen :: proc(rgb: u32) ---
	// A filled polygon of n points (x, y pairs), outlined. fill_alpha 0 leaves it hollow.
	poly :: proc(pts: [^]f32, n: i32, fill: u32, fill_alpha: f32, line: u32, dashed: bool) ---
	line :: proc(x1, y1, x2, y2: f32, rgb: u32) ---
	play_sound :: proc(sound: i32) ---
	// Bitmap text (m5x7). y is the baseline; x is the centre when centered.
	draw_text :: proc(x, y: f32, text: string, rgb: u32, scale: i32, centered: bool) ---
	// True when the page runs on a TV with only a remote (index.html?remote).
	remote_mode :: proc() -> b32 ---
	// The whole house, kept between visits: the Game struct's bytes. load_state returns how many bytes it
	// wrote into buf, 0 when there is no save.
	save_state :: proc(buf: rawptr, n: i32) ---
	load_state :: proc(buf: rawptr, n: i32) -> i32 ---
}

W :: 320
H :: 200
HORIZON :: 100
FOV_DEG :: 70
PITCH_DEG :: 25
NEAR :: 0.05
EYE :: 1.5
BACK :: 0.7 // the camera stands this far behind the centre of the player's cell
WALL_H :: 3.0
TOP :: 0.75 // table height

BG :: 0x050a07
FLOOR_LINE :: 0x1c4a2e
WALL_LINE :: 0x3fa866
WOOD :: 0xd08a4a // the bookcases
CARD :: 0xf2c14e // cardboard: the book boxes, the same amber as the other box games
CAMERA :: 0x5ac8fa // the camera stand
SCREEN :: 0x9cff6e // the terminals
FURNITURE :: 0x3fa866
HILITE :: 0xffffff
TEXT :: 0xd8f5dc
DIM :: 0x6f9a7a

// Cover colours: the five series first (one each), then the standalones'.
COVERS := [game.COLOURS]u32{0xe86fd0, 0xff8a5c, 0x7fd6ff, 0xc8a2ff, 0xfff07a, 0xff5c7a, 0x8affc1, 0xd8f5dc}

// A paperback, about 1.6 times real (108 x 175 x 25 mm) so it reads at this resolution.
BOOK_L :: 0.28 // its height, top to bottom
BOOK_W :: 0.17
BOOK_T :: 0.045

V3 :: [3]f32

Cam :: struct {
	pos:  V3,
	f, r: V3,
}

ctx: runtime.Context
state: game.Game
cam: Cam
focal: f32
pitch_cos, pitch_sin: f32
remote: bool
anim: f32 // seconds, for blinking lamps
save_t: f32 // seconds since the house was last saved

main :: proc() {
	ctx = context
	remote = bool(remote_mode())
	state = game.new_game()
	if n := load_state(&state, size_of(game.Game)); n > 0 && game.save_ok(&state, int(n)) {
		game.loaded(&state)
	} else {
		state = game.new_game()
	}
	flips_seen, shots_seen = state.stand.flips, state.stand.shots
	focal = (W / 2) / math.tan(f32(FOV_DEG) * math.PI / 360)
	pitch_cos, pitch_sin = math.cos(f32(PITCH_DEG) * math.PI / 180), math.sin(f32(PITCH_DEG) * math.PI / 180)
}

@(export)
press :: proc "c" (cmd: i32) {
	context = ctx
	if cmd < 0 || cmd > i32(max(game.Command)) {return}
	was := state.phase
	game.press(&state, game.Command(cmd))
	if was != state.phase {save_house()}
}

// Back on a TV remote: from play back to the title (true); on the title, false so the host app exits.
@(export)
back :: proc "c" () -> b32 {
	context = ctx
	if state.phase == .Title {return false}
	if state.phase == .Play {state.phase = .Title}
	save_house()
	return true
}

// The page asks this so a click on the title's bottom strip opens About instead of starting.
@(export)
on_title :: proc "c" () -> b32 {
	context = ctx
	return state.phase == .Title && !remote
}

// QA: advance the game by secs in 60 Hz frames and draw, for a browser that is not running frames.
@(export)
qa_advance :: proc "c" (secs: f32) {
	context = ctx
	for t: f32 = 0; t < secs; t += 1.0 / 60 {tick(1.0 / 60)}
	draw()
}

// QA: the next book of kind (a game.Kind) out of the boxes and onto the camera stand, the player facing it.
@(export)
qa_stand :: proc "c" (kind: i32) {
	context = ctx
	g := &state
	g.phase = .Play
	if g.stand.book >= 0 {return}
	b := qa_take(game.Kind(kind))
	if b < 0 {return}
	g.stand = {book = b, flips = g.stand.flips, shots = g.stand.shots}
	g.px, g.pz, g.facing = game.CAMERA_X + 1, game.CAMERA_Z, .West
	draw()
}

// QA: the next book of kind into terminal i in state st with steps done (running: 40% left), the player
// facing it.
@(export)
qa_term :: proc "c" (i, kind, st, steps: i32) {
	context = ctx
	g := &state
	g.phase = .Play
	b := qa_take(game.Kind(kind))
	if b < 0 {return}
	t := &g.terms[i]
	t^ = {book = b, state = game.Term_State(st), steps = int(steps)}
	if t.state == .Running {
		t.len = game.SPINE_SECONDS if game.Kind(kind) == .Spine else game.LOOKUP_SECONDS
		t.t = t.len * 0.4
	}
	g.px, g.pz, g.facing = game.TERM_X - 1, game.TERM_Z0 + int(i), .East
	draw()
}

// QA: shelves n books straight from the boxes, as if catalogued, to see full cases.
@(export)
qa_shelve :: proc "c" (n: i32) {
	context = ctx
	g := &state
	g.phase = .Play
	for _ in 0 ..< n {
		if g.taken >= game.HOUSE_BOOKS {break}
		b := int(g.order[g.taken])
		g.taken += 1
		qa_place(b)
	}
	draw()
}

// QA: everything shelved but one series book, which the player holds catalogued, facing its case.
@(export)
qa_nearly_done :: proc "c" () {
	context = ctx
	g := &state
	g.phase = .Play
	last := -1
	for g.taken < game.HOUSE_BOOKS {
		b := int(g.order[g.taken])
		g.taken += 1
		if last < 0 && g.books[b].series >= 0 {last = b; continue}
		qa_place(b)
	}
	g.held, g.held_stage = last, .Catalogued
	g.px, g.pz, g.facing = int(g.books[last].series) + 1, 1, .North
	draw()
}

// QA: a fresh house.
@(export)
qa_reset :: proc "c" () {
	context = ctx
	state.phase = .Play
	game.new_house(&state)
	save_house()
	draw()
}

qa_take :: proc(kind: game.Kind) -> int {
	g := &state
	for i in g.taken ..< game.HOUSE_BOOKS {
		if g.books[g.order[i]].kind == kind {
			g.order[i], g.order[g.taken] = g.order[g.taken], g.order[i]
			g.taken += 1
			return int(g.order[g.taken - 1])
		}
	}
	return -1
}

qa_place :: proc(b: int) {
	g := &state
	bk := &g.books[b]
	if bk.series >= 0 {
		g.series[bk.series].shelved[bk.volume - 1] = true
	} else {
		placed := false
		for c in 0 ..< game.STANDALONE_CASES {
			for &slot in g.standalone[c] {
				if slot == 0 && !placed {slot, placed = u8(b + 1), true}
			}
		}
	}
	g.shelved += 1
}

tick :: proc(dt: f32) {
	anim += dt
	game.update(&state, dt)
	ease_lean(dt)
	ease_stand(dt)
	for s in game.take_sounds(&state) {play_sound(i32(s))}
	save_t += dt
	if save_t >= 1 && state.phase == .Play {save_house()}
}

save_house :: proc() {
	save_t = 0
	save_state(&state, size_of(game.Game))
}

@(export)
step :: proc(dt: f64, c: runtime.Context) -> bool {
	context = ctx
	tick(f32(min(dt, 0.1)))
	draw()
	free_all(context.temp_allocator)
	return true
}

// --- Camera and projection -------------------------------------------------------------------

dir_v :: proc(d: game.Dir) -> V3 {
	return {f32(game.DIR_DX[d]), 0, f32(game.DIR_DZ[d])}
}

// Facing the camera stand or a terminal the player leans in, as at Bootlegger's tables, so the book and
// the screen read at this resolution. lean eases between 0 and 1.
Lean :: struct {
	back, eye, pitch_deg: f32,
}
LEAN_STAND :: Lean{-0.2, 1.45, 42}
LEAN_TERM :: Lean{0.05, 1.4, 24}
LEAN_BOXES :: Lean{0.45, 1.7, 40} // looking down into the open box
LEAN_SPEED :: 4

lean: f32
lean_to := LEAN_STAND

ease_lean :: proc(dt: f32) {
	target: f32 = 0
	if state.phase == .Play {
		#partial switch game.faced_spot(&state).st {
		case .Camera:
			target, lean_to = 1, LEAN_STAND
		case .Terminal:
			target, lean_to = 1, LEAN_TERM
		case .Boxes:
			target, lean_to = 1, LEAN_BOXES
		}
	}
	if lean < target {lean = min(target, lean + dt * LEAN_SPEED)} else {lean = max(target, lean - dt * LEAN_SPEED)}
}

make_cam :: proc(g: ^game.Game) -> Cam {
	f := dir_v(g.facing)
	r := dir_v(game.turn(g.facing, 1))
	k := lean * lean * (3 - 2 * lean) // smoothstep
	back := BACK + (lean_to.back - BACK) * k
	eye := EYE + (lean_to.eye - EYE) * k
	pitch := (f32(PITCH_DEG) + (lean_to.pitch_deg - f32(PITCH_DEG)) * k) * math.PI / 180
	pitch_cos, pitch_sin = math.cos(pitch), math.sin(pitch)
	pos := V3{f32(g.px) + 0.5, eye, f32(g.pz) + 0.5} - f * back
	return {pos, f, r}
}

to_cam :: proc(p: V3) -> V3 {
	d := p - cam.pos
	y, z := d.y, d.x * cam.f.x + d.z * cam.f.z
	return {d.x * cam.r.x + d.z * cam.r.z, y * pitch_cos + z * pitch_sin, z * pitch_cos - y * pitch_sin}
}

project :: proc(c: V3) -> (x, y: f32) {
	return W / 2 + c.x / c.z * focal, HORIZON - c.y / c.z * focal
}

// Clips a camera-space polygon to the near plane and draws it.
draw_cam_poly :: proc(pts: []V3, fill: u32, fill_alpha: f32, line_rgb: u32, dashed := false) {
	clipped: [12]V3
	n := 0
	for i in 0 ..< len(pts) {
		a := pts[i]
		b := pts[(i + 1) % len(pts)]
		a_in, b_in := a.z >= NEAR, b.z >= NEAR
		if a_in {
			clipped[n] = a
			n += 1
		}
		if a_in != b_in {
			t := (NEAR - a.z) / (b.z - a.z)
			clipped[n] = a + (b - a) * t
			n += 1
		}
	}
	if n < 3 {return}
	flat: [24]f32
	for i in 0 ..< n {
		flat[i * 2], flat[i * 2 + 1] = project(clipped[i])
	}
	poly(&flat[0], i32(n), fill, fill_alpha, line_rgb, dashed)
}

// A world polygon filled with the background (hiding what is behind it) or hollow (fill_alpha 0).
draw_world_poly :: proc(pts: []V3, fill_alpha: f32, line_rgb: u32, dashed := false) {
	fill_world_poly(pts, BG, fill_alpha, line_rgb, dashed)
}

fill_world_poly :: proc(pts: []V3, fill: u32, fill_alpha: f32, line_rgb: u32, dashed := false) {
	c: [8]V3
	for p, i in pts {c[i] = to_cam(p)}
	draw_cam_poly(c[:len(pts)], fill, fill_alpha, line_rgb, dashed)
}

draw_world_line :: proc(a, b: V3, rgb: u32) {
	ca, cb := to_cam(a), to_cam(b)
	if ca.z < NEAR && cb.z < NEAR {return}
	if ca.z < NEAR {ca = ca + (cb - ca) * ((NEAR - ca.z) / (cb.z - ca.z))}
	if cb.z < NEAR {cb = cb + (ca - cb) * ((NEAR - cb.z) / (ca.z - cb.z))}
	x1, y1 := project(ca)
	x2, y2 := project(cb)
	line(x1, y1, x2, y2, rgb)
}

BOX_FACES := [6][4]int{{0, 2, 6, 4}, {1, 3, 7, 5}, {0, 1, 5, 4}, {2, 3, 7, 6}, {0, 1, 3, 2}, {4, 5, 7, 6}}

// Draws the faces of a box that face the camera. corners are in camera space; bit 0 of the index is
// the high x, bit 1 the high y, bit 2 the high z.
draw_cam_box :: proc(corners: [8]V3, fill_alpha: f32, line_rgb: u32, dashed: bool) {
	centre: V3
	for c in corners {centre += c}
	centre /= 8
	for face in BOX_FACES {
		q := [4]V3{corners[face[0]], corners[face[1]], corners[face[2]], corners[face[3]]}
		fc := (q[0] + q[1] + q[2] + q[3]) / 4
		n := fc - centre
		if n.x * fc.x + n.y * fc.y + n.z * fc.z >= 0 {continue} // facing away
		draw_cam_poly(q[:], BG, fill_alpha, line_rgb, dashed)
	}
}

draw_world_box :: proc(lo, hi: V3, fill_alpha: f32, line_rgb: u32, dashed := false) {
	corners: [8]V3
	for i in 0 ..< 8 {
		p := V3{lo.x if i & 1 == 0 else hi.x, lo.y if i & 2 == 0 else hi.y, lo.z if i & 4 == 0 else hi.z}
		corners[i] = to_cam(p)
	}
	draw_cam_box(corners, fill_alpha, line_rgb, dashed)
}

// A box standing on point c (its bottom centre), size sx by sy by sz.
box_on :: proc(c: V3, sx, sy, sz: f32, fill_alpha: f32, rgb: u32) {
	draw_world_box({c.x - sx / 2, c.y, c.z - sz / 2}, {c.x + sx / 2, c.y + sy, c.z + sz / 2}, fill_alpha, rgb)
}

// A flat rectangle at height y from (x0, z0) to (x1, z1).
flat_rect :: proc(x0, z0, x1, z1, y: f32, fill: u32, fill_alpha: f32, rgb: u32) {
	q := [4]V3{{x0, y, z0}, {x1, y, z0}, {x1, y, z1}, {x0, y, z1}}
	fill_world_poly(q[:], fill, fill_alpha, rgb)
}

blink :: proc() -> bool {return int(anim * 3) % 2 == 0}

cover :: proc(b: int) -> u32 {return COVERS[state.books[b].colour]}

// --- Books -----------------------------------------------------------------------------------

// A book lying with its top edge toward toward (-1: -x, away from someone facing west; +1: +x, away from
// someone facing east), centred on (c.x, c.z), its bottom face at c.y, turned angle radians about its long
// axis (pi: back up). Cover details are drawn when it lies flat.
book_lying :: proc(b: int, c: V3, angle: f32, toward: f32 = -1) {
	rgb := cover(b)
	ca, sa := math.cos(angle), math.sin(angle)
	mid := V3{c.x, c.y + BOOK_T / 2, c.z}
	corners: [8]V3
	for i in 0 ..< 8 {
		lx: f32 = BOOK_L / 2 if i & 1 != 0 else -BOOK_L / 2
		ly: f32 = BOOK_T / 2 if i & 2 != 0 else -BOOK_T / 2
		lz: f32 = BOOK_W / 2 if i & 4 != 0 else -BOOK_W / 2
		corners[i] = to_cam(mid + {lx, ly * ca - lz * sa, ly * sa + lz * ca})
	}
	draw_cam_box(corners, 1, rgb, false)
	if math.abs(sa) > 0.01 {return} // mid-flip
	back_up := ca < 0
	bk := &state.books[b]
	y := c.y + BOOK_T + 0.002
	top := c.x + toward * BOOK_L / 2
	at :: proc(top, toward, d: f32) -> f32 {return top - toward * d} // d down from the top edge
	// z to the reader's right: -z facing west, +z facing east.
	zr := toward
	if !back_up {
		// Title and author lines near the top; a barcode in the bottom corner when the ISBN is on the front.
		for l in ([3][2]f32{{0.05, 0.32}, {0.08, 0.25}, {0.13, 0.15}}) {
			xx := at(top, toward, l[0])
			draw_world_line({xx, y, c.z - BOOK_W * l[1]}, {xx, y, c.z + BOOK_W * l[1]}, rgb if l[0] < 0.1 else DIM)
		}
		if bk.kind == .Front {barcode(at(top, toward, BOOK_L - 0.07), c.z + zr * BOOK_W * 0.12, y)}
	} else {
		// The blurb, and the barcode when the ISBN is on the back.
		for i in 0 ..< 4 {
			xx := at(top, toward, 0.05 + f32(i) * 0.03)
			draw_world_line({xx, y, c.z - BOOK_W * 0.32}, {xx, y, c.z + BOOK_W * 0.32}, DIM)
		}
		if bk.kind == .Back {barcode(at(top, toward, BOOK_L - 0.07), c.z, y)}
	}
}

// A small barcode at (x, z) on a surface at height y: a white patch with bars.
barcode :: proc(x, z, y: f32) {
	flat_rect(x - 0.03, z - 0.045, x + 0.03, z + 0.045, y, HILITE, 0.9, HILITE)
	for i in 0 ..< 6 {
		zz := z - 0.035 + f32(i) * 0.014
		draw_world_line({x - 0.022, y + 0.001, zz}, {x + 0.022, y + 0.001, zz}, BG)
	}
}

// --- The camera stand ------------------------------------------------------------------------
// A table against the west wall with a lit lid on it and a webcam on an arm looking down at the book.

flips_seen, shots_seen: int
flip_p: f32 = 1 // 0..1 through the latest flip
flash: f32 // seconds of the latest shot's flash left
FLIP_SECONDS :: 0.35

ease_stand :: proc(dt: f32) {
	s := &state.stand
	if s.flips != flips_seen {
		flips_seen = s.flips
		flip_p = 0
	}
	if s.shots != shots_seen {
		shots_seen = s.shots
		flash = 0.2
	}
	flip_p = min(1, flip_p + dt / FLIP_SECONDS)
	flash = max(0, flash - dt)
}

camera_stand :: proc(x, z: int, rgb: u32) {
	fx, fz := f32(x), f32(z)
	c := table(x, z, FURNITURE)
	lid: f32 = TOP + 0.03
	draw_world_box({fx + 0.18, TOP, fz + 0.2}, {fx + 0.8, lid, fz + 0.8}, 1, rgb)
	// The arm up from the back of the table and over the lid.
	ARM_Y :: 1.6
	draw_world_line({fx + 0.12, TOP, c.z}, {fx + 0.12, ARM_Y, c.z}, rgb)
	draw_world_line({fx + 0.12, ARM_Y, c.z}, {c.x, ARM_Y, c.z}, rgb)
	s := &state.stand
	if s.book >= 0 {
		// Front up is angle 0; a flip turns it half over and back down.
		angle: f32 = math.PI if s.back_up else 0
		lift: f32 = 0
		if flip_p < 1 && s.back_up {
			angle = math.PI * flip_p
			lift = math.sin(math.PI * flip_p) * 0.1
		}
		book_lying(s.book, {c.x, lid + lift, c.z}, angle)
	}
	cam_lo := V3{c.x - 0.06, ARM_Y - 0.08, c.z - 0.05}
	cam_hi := V3{c.x + 0.06, ARM_Y, c.z + 0.05}
	draw_world_box(cam_lo, cam_hi, 1, HILITE if flash > 0 else rgb)
	if flash > 0 {
		// The shot: light from the lens to the lid's corners.
		lens := V3{c.x, ARM_Y - 0.08, c.z}
		for p in ([4]V3{{fx + 0.22, lid, fz + 0.24}, {fx + 0.76, lid, fz + 0.24}, {fx + 0.76, lid, fz + 0.76}, {fx + 0.22, lid, fz + 0.76}}) {
			draw_world_line(lens, p, HILITE)
		}
	}
}

// --- The book boxes --------------------------------------------------------------------------
// Against the west wall: the closed boxes stacked at the back, the open one in front with what is left in
// it standing spine up.

BOX_S :: 0.42

book_boxes :: proc(x, z: int, rgb: u32) {
	g := &state
	fx, fz := f32(x), f32(z)
	box, left := game.open_box(g)
	closed := game.BOXES - box - 1
	// Closed boxes in two stacks side by side, the farther stack drawn first, each from the bottom up.
	col_z := [2]f32{fz + 0.05, fz + 0.53}
	first := 0 if math.abs(col_z[0] + BOX_S / 2 - cam.pos.z) > math.abs(col_z[1] + BOX_S / 2 - cam.pos.z) else 1
	for k in 0 ..< 2 {
		col := (first + k) % 2
		for i := col; i < closed; i += 2 {
			y := f32(i / 2) * BOX_S
			zz := col_z[col]
			draw_world_box({fx + 0.05, y, zz}, {fx + 0.05 + BOX_S, y + BOX_S, zz + BOX_S}, 1, rgb)
			draw_world_line({fx + 0.05 + BOX_S / 2, y + BOX_S + 0.002, zz}, {fx + 0.05 + BOX_S / 2, y + BOX_S + 0.002, zz + BOX_S}, rgb)
		}
	}
	if box >= game.BOXES {return}
	// The open box: walls behind the books, the books, then the walls in front of them.
	x0, x1 := fx + 0.52, fx + 0.94
	z0, z1 := fz + 0.29, fz + 0.71
	BH :: 0.22
	wall :: proc(a, b: [2]f32, rgb: u32) {
		q := [4]V3{{a.x, 0, a.y}, {b.x, 0, b.y}, {b.x, BH, b.y}, {a.x, BH, a.y}}
		draw_world_poly(q[:], 1, rgb)
	}
	near_z := z0 if cam.pos.z < (z0 + z1) / 2 else z1
	far_z := z1 if near_z == z0 else z0
	wall({x0, z0}, {x0, z1}, rgb) // the west wall, always behind
	wall({x0, far_z}, {x1, far_z}, rgb)
	flat_rect(x0, z0, x1, z1, 0.002, BG, 1, rgb)
	// Books in two rows along x, six along z, far to near.
	Slot :: struct {
		b:    int,
		p:    V3,
		dist: f32,
	}
	slots: [game.BOX_BOOKS]Slot
	n := 0
	for k in 0 ..< left {
		i := game.BOX_BOOKS - left + k // the slot in the box this book stands in
		row, col := i / 6, i % 6
		p := V3{x0 + 0.105 + f32(row) * 0.21, 0.004, z0 + 0.035 + f32(col) * 0.07}
		d := p - cam.pos
		slots[n] = {int(g.order[g.taken + k]), p, d.x * d.x + d.z * d.z}
		n += 1
	}
	for i in 1 ..< n {
		for j := i; j > 0 && slots[j - 1].dist < slots[j].dist; j -= 1 {slots[j - 1], slots[j] = slots[j], slots[j - 1]}
	}
	for s in slots[:n] {box_on(s.p, BOOK_W - 0.02, BOOK_L, BOOK_T, 1, cover(s.b))}
	wall({x0, near_z}, {x1, near_z}, rgb)
	wall({x1, z0}, {x1, z1}, rgb) // the east wall, facing the room
}

// --- The terminals ---------------------------------------------------------------------------
// Against the east wall: a monitor and keyboard on a desk, and a tray where the book lies while it is
// looked up.

terminal :: proc(x, z, i: int, rgb: u32) {
	g := &state
	fx, fz := f32(x), f32(z)
	c := table(x, z, FURNITURE)
	t := &g.terms[i]
	// The keyboard, in front of the monitor.
	draw_world_box({fx + 0.2, TOP, fz + 0.14}, {fx + 0.34, TOP + 0.02, fz + 0.58}, 1, rgb)
	// The book in the tray, to the south.
	if t.book >= 0 {book_lying(t.book, {fx + 0.36, TOP, fz + 0.75}, 0, 1)}
	// The monitor, its screen facing west.
	SX :: 0.5
	draw_world_line({fx + 0.65, TOP, c.z - 0.15}, {fx + 0.65, TOP + 0.05, c.z - 0.15}, rgb)
	draw_world_box({fx + SX, TOP + 0.05, fz + 0.1}, {fx + 0.8, TOP + 0.4, fz + 0.62}, 1, rgb)
	scr :: proc(fx, fz, u, v: f32) -> V3 {return {fx + SX - 0.004, TOP + 0.1 + v * 0.25, fz + 0.16 + u * 0.4}}
	rect :: proc(fx, fz, u0, v0, u1, v1: f32, fill: u32, alpha: f32, rgb: u32) {
		q := [4]V3{scr(fx, fz, u0, v0), scr(fx, fz, u1, v0), scr(fx, fz, u1, v1), scr(fx, fz, u0, v1)}
		fill_world_poly(q[:], fill, alpha, rgb)
	}
	switch t.state {
	case .Empty:
		rect(fx, fz, 0, 0, 1, 1, BG, 1, DIM)
	case .Ready:
		rect(fx, fz, 0, 0, 1, 1, BG, 1, rgb)
		if blink() {rect(fx, fz, 0.1, 0.45, 0.16, 0.6, rgb, 1, rgb)}
	case .Steps:
		rect(fx, fz, 0, 0, 1, 1, BG, 1, rgb)
		for k in 0 ..< game.SPINE_STEPS {
			lit := k < t.steps
			u := 0.12 + f32(k) * 0.28
			rect(fx, fz, u, 0.35, u + 0.2, 0.65, rgb, 1 if lit else 0, rgb)
		}
	case .Running:
		rect(fx, fz, 0, 0, 1, 1, BG, 1, rgb)
		rect(fx, fz, 0.1, 0.4, 0.9, 0.6, BG, 1, rgb)
		p := 1 - t.t / max(t.len, 0.001)
		if p > 0.01 {rect(fx, fz, 0.1, 0.4, 0.1 + 0.8 * p, 0.6, HILITE, 0.8, HILITE)}
	case .Found:
		rect(fx, fz, 0, 0, 1, 1, rgb, 0.35 if blink() else 0.2, rgb)
		draw_world_line(scr(fx, fz, 0.3, 0.5), scr(fx, fz, 0.45, 0.3), HILITE)
		draw_world_line(scr(fx, fz, 0.45, 0.3), scr(fx, fz, 0.72, 0.75), HILITE)
	}
}

// --- The bookcases ---------------------------------------------------------------------------
// Low cases, two rows of six. North-wall cases face south; south-wall cases face north. A point on a case
// is (u across as its user sees it, v up, w back from the front).

CASE_U :: 0.9
CASE_D :: 0.38
CASE_FRONT :: 0.42 // how far the front stands out from the wall
ROW_V := [game.CASE_ROWS]f32{0.56, 0.1} // the upper row first: slots read top row, left to right
CASE_TOP :: 1.0
SLOT_U :: 0.13

case_pt :: proc(x: int, north: bool, u, v, w: f32) -> V3 {
	fx := f32(x)
	if north {return {fx + 0.05 + u, v, CASE_FRONT - w}}
	return {fx + 0.95 - u, v, f32(game.GRID_D) - CASE_FRONT + w}
}

case_box :: proc(x: int, north: bool, u0, v0, w0, u1, v1, w1: f32, rgb: u32, dashed := false) {
	a, b := case_pt(x, north, u0, v0, w0), case_pt(x, north, u1, v1, w1)
	draw_world_box({min(a.x, b.x), min(a.y, b.y), min(a.z, b.z)}, {max(a.x, b.x), max(a.y, b.y), max(a.z, b.z)}, 1, rgb, dashed)
}

case_rect :: proc(x: int, north: bool, u0, v0, u1, v1, w: f32, rgb: u32, dashed: bool) {
	q := [4]V3{case_pt(x, north, u0, v0, w), case_pt(x, north, u1, v0, w), case_pt(x, north, u1, v1, w), case_pt(x, north, u0, v1, w)}
	draw_world_poly(q[:], 0, rgb, dashed)
}

slot_u :: proc(k: int) -> f32 {return 0.06 + (f32(k % game.CASE_COLS) + 0.5) * SLOT_U}

// Slot contents for one case: a book index, -1 for an empty slot, -2 for a missing volume (a dashed gap),
// -3 for no slot at all (past the end of a series).
bookcase :: proc(x: int, north: bool, rgb, sign: u32, slots: [game.CASE_SLOTS]int) {
	T :: 0.03
	// Back panel, then the gaps for missing volumes drawn on it.
	case_box(x, north, 0, 0, CASE_D - T, CASE_U, CASE_TOP, CASE_D, rgb)
	for k in 0 ..< game.CASE_SLOTS {
		if slots[k] != -2 {continue}
		v := ROW_V[k / game.CASE_COLS]
		case_rect(x, north, slot_u(k) - BOOK_T / 2, v + 0.01, slot_u(k) + BOOK_T / 2, v + BOOK_L, CASE_D - T - 0.003, DIM, true)
	}
	// Sides: the far one now, the near one last.
	sa, sb := case_pt(x, north, T / 2, 0, 0), case_pt(x, north, CASE_U - T / 2, 0, 0)
	a_far := math.abs(sa.x - cam.pos.x) > math.abs(sb.x - cam.pos.x)
	side :: proc(x: int, north: bool, u: f32, rgb: u32) {case_box(x, north, u, 0, 0, u + 0.03, CASE_TOP, CASE_D - 0.03, rgb)}
	side(x, north, 0 if a_far else CASE_U - T, rgb)
	for r in ([2]int{1, 0}) { 	// the lower row, then the upper row
		v := ROW_V[r]
		case_box(x, north, T, v - 0.04, 0, CASE_U - T, v, CASE_D - T, rgb) // the plank under the row
		for c in 0 ..< game.CASE_COLS {
			k := r * game.CASE_COLS + c
			if slots[k] < 0 {continue}
			u := slot_u(k)
			case_box(x, north, u - BOOK_T / 2, v, 0.02, u + BOOK_T / 2, v + BOOK_L, 0.02 + BOOK_W, cover(slots[k]))
		}
	}
	case_box(x, north, 0, CASE_TOP - 0.04, 0, CASE_U, CASE_TOP, CASE_D - T, rgb) // the top
	// The sign on top: a series case's in its colour.
	case_box(x, north, 0.3, CASE_TOP, 0.12, 0.6, CASE_TOP + 0.12, 0.15, sign)
	side(x, north, CASE_U - T if a_far else 0, rgb)
}

series_case :: proc(x, s: int, rgb: u32) {
	g := &state
	sr := &g.series[s]
	slots: [game.CASE_SLOTS]int
	for k in 0 ..< game.CASE_SLOTS {
		switch {
		case k >= sr.length:
			slots[k] = -3
		case !sr.owned[k]:
			slots[k] = -2
		case sr.shelved[k]:
			slots[k] = series_book(s, k + 1)
		case:
			slots[k] = -1
		}
	}
	bookcase(x, true, rgb, COVERS[sr.colour], slots)
}

series_book :: proc(s, volume: int) -> int {
	for &b, i in state.books {if int(b.series) == s && int(b.volume) == volume {return i}}
	return -1
}

standalone_case :: proc(x, c: int, rgb: u32) {
	slots: [game.CASE_SLOTS]int
	for k in 0 ..< game.CASE_SLOTS {slots[k] = int(state.standalone[c][k]) - 1}
	bookcase(x, false, rgb, rgb, slots)
}

// --- Fixtures --------------------------------------------------------------------------------

table :: proc(x, z: int, rgb: u32) -> V3 {
	fx, fz := f32(x), f32(z)
	for c in ([4][2]f32{{0.14, 0.14}, {0.86, 0.14}, {0.14, 0.86}, {0.86, 0.86}}) {
		draw_world_line({fx + c[0], 0, fz + c[1]}, {fx + c[0], TOP - 0.05, fz + c[1]}, rgb)
	}
	draw_world_box({fx + 0.08, TOP - 0.05, fz + 0.08}, {fx + 0.92, TOP, fz + 0.92}, 1, rgb)
	return {fx + 0.5, TOP, fz + 0.5}
}

// --- The scene -------------------------------------------------------------------------------

Cell :: struct {
	x, z: int,
	dist: f32,
}

draw_floor :: proc() {
	for x in 0 ..= game.GRID_W {
		draw_world_line({f32(x), 0, 0}, {f32(x), 0, f32(game.GRID_D)}, FLOOR_LINE)
	}
	for z in 0 ..= game.GRID_D {
		draw_world_line({0, 0, f32(z)}, {f32(game.GRID_W), 0, f32(z)}, FLOOR_LINE)
	}
}

// A wall on side d of cell (x, z), seen only from inside the room.
draw_wall :: proc(x, z: int, d: game.Dir) {
	fx, fz := f32(x), f32(z)
	a, b: [2]f32
	switch d {
	case .North:
		if cam.pos.z < fz {return}
		a, b = {fx, fz}, {fx + 1, fz}
	case .South:
		if cam.pos.z > fz + 1 {return}
		a, b = {fx, fz + 1}, {fx + 1, fz + 1}
	case .West:
		if cam.pos.x < fx {return}
		a, b = {fx, fz}, {fx, fz + 1}
	case .East:
		if cam.pos.x > fx + 1 {return}
		a, b = {fx + 1, fz}, {fx + 1, fz + 1}
	}
	q := [4]V3{{a[0], 0, a[1]}, {b[0], 0, b[1]}, {b[0], WALL_H, b[1]}, {a[0], WALL_H, a[1]}}
	draw_world_poly(q[:], 1, WALL_LINE)
}

draw_cell :: proc(x, z: int) {
	g := &state
	for d in game.Dir {
		if !game.in_room(x + game.DIR_DX[d], z + game.DIR_DZ[d]) {draw_wall(x, z, d)}
	}
	sp := game.spot_at(x, z)
	fx, fz := game.faced(g)
	faced := g.phase == .Play && fx == x && fz == z
	hi :: proc(faced: bool, rgb: u32) -> u32 {return HILITE if faced else rgb}
	switch sp.st {
	case .None:
	case .Boxes:
		book_boxes(x, z, hi(faced, CARD))
	case .Camera:
		camera_stand(x, z, hi(faced, CAMERA))
	case .Terminal:
		terminal(x, z, sp.idx, hi(faced, SCREEN))
	case .Series_Case:
		series_case(x, sp.idx, hi(faced, WOOD))
	case .Standalone_Case:
		standalone_case(x, sp.idx, hi(faced, WOOD))
	}
}

draw_scene :: proc() {
	cam = make_cam(&state)
	draw_floor()
	cells: [game.GRID_W * game.GRID_D]Cell
	count := 0
	for z in 0 ..< game.GRID_D {
		for x in 0 ..< game.GRID_W {
			dx := f32(x) + 0.5 - cam.pos.x
			dz := f32(z) + 0.5 - cam.pos.z
			cells[count] = {x, z, dx * dx + dz * dz}
			count += 1
		}
	}
	for i in 1 ..< count { 	// far to near
		c := cells[i]
		j := i - 1
		for j >= 0 && cells[j].dist < c.dist {
			cells[j + 1] = cells[j]
			j -= 1
		}
		cells[j + 1] = c
	}
	for c in cells[:count] {draw_cell(c.x, c.z)}
}

// The book in the hands, low in the view, hollow so it hides nothing.
draw_held :: proc() {
	if state.held < 0 {return}
	lo, hi := V3{-0.13, -0.5, 0.72}, V3{0.13, -0.455, 0.98}
	corners: [8]V3
	for i in 0 ..< 8 {
		corners[i] = {lo.x if i & 1 == 0 else hi.x, lo.y if i & 2 == 0 else hi.y, lo.z if i & 4 == 0 else hi.z}
	}
	draw_cam_box(corners, 0, cover(state.held), false)
}

// --- HUD -------------------------------------------------------------------------------------

text :: proc(x, y: f32, s: string, rgb: u32 = TEXT, scale: i32 = 1, centered := false) {
	draw_text(x, y, s, rgb, scale, centered)
}

clock :: proc(buf: []u8, secs: f32) -> string {
	s := int(secs)
	if s >= 3600 {return fmt.bprintf(buf, "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60)}
	return fmt.bprintf(buf, "%d:%02d", s / 60, s % 60)
}

draw_hud :: proc() {
	g := &state
	buf: [96]u8
	switch g.phase {
	case .About:
		fill_band(30, 146)
		text(W / 2, 48, "ABOUT", HILITE, 2, true)
		text(W / 2, 66, "Stacked Librarian of SPLORR!!", TEXT, 1, true)
		text(W / 2, 78, "A SPLORR!! game by TheGrumpyGameDev.", TEXT, 1, true)
		text(W / 2, 94, "Made in Odin by an AI agent (Claude Code)", DIM, 1, true)
		text(W / 2, 104, "at the author's direction.", DIM, 1, true)
		text(W / 2, 118, "Font: m5x7 by Daniel Linssen (CC0).", DIM, 1, true)
		text(W / 2, 128, "Music and sounds made in Web Audio.", DIM, 1, true)
		text(W / 2, 140, "The books and their authors are made up.", DIM, 1, true)
		text(W / 2, 162, "Press Space or click to go back", HILITE, 1, true)
		return
	case .Title:
		fill_band(36, 144)
		text(W / 2, 58, "STACKED LIBRARIAN", HILITE, 2, true)
		text(W / 2, 70, "of SPLORR!!", HILITE, 1, true)
		text(W / 2, 84, "Unbox. Shoot. Turn it over. Look it up. Shelve. Again.", TEXT, 1, true)
		text(W / 2, 94, "Catalogue the whole house, box by box.", TEXT, 1, true)
		if remote {
			text(W / 2, 108, "Up/Down: walk   Left/Right: turn", DIM, 1, true)
			text(W / 2, 118, "Rewind/Fast-forward: sidestep   Back: quit", DIM, 1, true)
			text(W / 2, 128, "Select: use whatever you face", DIM, 1, true)
			text(W / 2, 160, "Press Select to start", HILITE, 1, true)
		} else {
			text(W / 2, 108, "W/S or Up/Down: walk   Q/E or Left/Right: turn", DIM, 1, true)
			text(W / 2, 118, "A/D: sidestep   Space: use whatever you face", DIM, 1, true)
			text(W / 2, 128, "Mouse: click sides to turn, top to walk, bottom to use", DIM, 1, true)
			text(W / 2, 138, "M: music on/off   I: about", DIM, 1, true)
			text(W / 2, 160, "Press Space or click to continue" if g.shelved > 0 || g.taken > 0 else "Press Space or click to start", HILITE, 1, true)
			text(W / 2, 174, "About: press I or click here", DIM, 1, true)
		}
		if g.houses > 0 {
			cb: [16]u8
			text(W / 2, 149, fmt.bprintf(buf[:], "Houses catalogued %d   Best %s", g.houses, clock(cb[:], g.best)), DIM, 1, true)
		}
		return
	case .Done:
		draw_done()
		return
	case .Play:
	}
	box, left := game.open_box(g)
	bb: [32]u8
	text(4, 10, fmt.bprintf(bb[:], "BOX %d/%d  %d LEFT", box + 1, game.BOXES, left) if box < game.BOXES else "BOXES EMPTY")
	text(W / 2, 10, fmt.bprintf(buf[:], "SHELVED %d/%d", g.shelved, game.HOUSE_BOOKS), TEXT, 1, true)
	cb: [16]u8
	t := clock(cb[:], g.time)
	text(W - 4 - f32(len(t)) * 5, 10, t, DIM)
	// The terminals at a glance.
	tx: f32 = 4
	for &tm, i in g.terms {
		tb: [16]u8
		s: string
		col: u32 = DIM
		switch tm.state {
		case .Empty:
			s = fmt.bprintf(tb[:], "T%d --", i + 1)
		case .Ready, .Steps:
			s = fmt.bprintf(tb[:], "T%d IN", i + 1)
			col = TEXT
		case .Running:
			s = fmt.bprintf(tb[:], "T%d %ds", i + 1, int(tm.t + 0.99))
			col = TEXT
		case .Found:
			s = fmt.bprintf(tb[:], "T%d OK", i + 1)
			col = HILITE
		}
		text(tx, 20, s, col)
		tx += 34
	}
	if g.held >= 0 {
		hb, hb2: [64]u8
		h := fmt.bprintf(hb[:], "HOLDING %s", game.held_text(g, hb2[:]))
		text(W - 4 - 5 * f32(len(h)), 20, h, DIM)
	}
	draw_held()
	if g.message != "" {
		backed_line(H - 6, g.message, HILITE)
	} else {
		d := game.describe(g)
		if d != "" {backed_line(H - 6, d, DIM)}
	}
}

// The end card (the user, December 18, 2026: "one house, then done").
draw_done :: proc() {
	g := &state
	buf: [96]u8
	cb: [16]u8
	fill_band(40, 128)
	text(W / 2, 62, "HOUSE CATALOGUED", HILITE, 2, true)
	text(W / 2, 80, fmt.bprintf(buf[:], "%d books shelved in %s", game.HOUSE_BOOKS, clock(cb[:], g.time)), TEXT, 1, true)
	complete, missing := 0, 0
	for &sr in g.series {
		if game.series_complete(&sr) {complete += 1}
		missing += sr.length - game.series_owned(&sr)
	}
	text(W / 2, 92, fmt.bprintf(buf[:], "Whole series: %d of %d. Volumes missing: %d.", complete, game.SERIES, missing), TEXT, 1, true)
	text(W / 2, 104, fmt.bprintf(buf[:], "Best time %s. Houses catalogued: %d.", clock(cb[:], g.best), g.houses), DIM, 1, true)
	text(W / 2, 150, "Press Space or click for the next house", HILITE, 1, true)
}

// A centred line of text on a dark backing, so the scene's lines don't run through it.
backed_line :: proc(y: f32, s: string, rgb: u32) {
	w := f32(len(s)) * 5 + 12
	x0, x1 := max(0, W / 2 - w / 2), min(W, W / 2 + w / 2)
	pts := [8]f32{x0, y - 9, x1, y - 9, x1, y + 3, x0, y + 3}
	poly(&pts[0], 4, BG, 0.85, BG, false)
	text(W / 2, y, s, rgb, 1, true)
}

fill_band :: proc(y, h: f32) {
	pts := [8]f32{0, y, W, y, W, y + h, 0, y + h}
	poly(&pts[0], 4, BG, 0.85, BG, false)
}

draw :: proc() {
	clear_screen(BG)
	draw_scene()
	draw_hud()
}
