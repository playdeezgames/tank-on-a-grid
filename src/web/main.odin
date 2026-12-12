// Browser layer: wireframe 3D drawing (Poips!' renderer and look, after Pair the Tiles), sounds and
// input routing. Rules and state live in package game.
#+build js
package main

import "base:runtime"
import "core:fmt"
import "core:math"
import "tank:game"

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
}

W :: 320
H :: 200
HORIZON :: 100
FOV_DEG :: 70
PITCH_DEG :: 74 // nearly top-down, as Pair the Tiles and Poips!
NEAR :: 0.05

BG :: 0x050a07
FLOOR_LINE :: 0x1c4a2e
FURNITURE :: 0x3fa866
TILE_LINE :: 0x2f5a3a
TILE_FILL :: 0x0b1a11
HILITE :: 0xffffff
TEXT :: 0xd8f5dc
DIM :: 0x6f9a7a
AMBER :: 0xf2c14e
CYAN :: 0x5ac8fa
MAGENTA :: 0xe86fd0
TREAD :: 0x4f7a5a

// A floor tile, in cells (a cell is 1 by 1).
TILE_W :: 0.92
TILE_H :: 0.06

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
anim: f32
hover_cell := -1
hover_cap := -1
flash_cmd: game.Command
flash_t: f32 // seconds the key just used stays lit on screen

// Every command goes through here, so its keycap on screen lights up.
send :: proc(cmd: game.Command) {
	if state.phase == .Play {flash_cmd, flash_t = cmd, 0.25}
	game.press(&state, cmd)
}

main :: proc() {
	ctx = context
	state = game.new_game()
	focal = (W / 2) / math.tan(f32(FOV_DEG) * math.PI / 360)
	pitch_cos, pitch_sin = math.cos(f32(PITCH_DEG) * math.PI / 180), math.sin(f32(PITCH_DEG) * math.PI / 180)
}

@(export)
press :: proc "c" (cmd: i32) {
	context = ctx
	if cmd < 0 || cmd > i32(max(game.Command)) {return}
	send(game.Command(cmd))
}

// A click or tap at logical pixel (x, y): the left button (or a tap) on a tile ahead drives forward, behind
// backs up, to a side turns the hull toward it; the right button points the turret at it; or a button in
// the bottom strip.
@(export)
click :: proc "c" (x, y: f32, button: i32) {
	context = ctx
	if state.phase != .Play {
		game.press(&state, .Start)
		return
	}
	if y >= STRIP_Y {
		b := int(x / (W / f32(len(BUTTONS))))
		if b >= 0 && b < len(BUTTONS) {send(BUTTONS[b].cmd)}
		return
	}
	if k := cap_at(x, y); k >= 0 {
		send(CAPS[k].cmd)
		return
	}
	if i := cell_at(x, y); i >= 0 {game.click(&state, i % game.GRID_W, i / game.GRID_W, button == 2)}
}

// The pointer over a tile marks it.
@(export)
hover :: proc "c" (x, y: f32) {
	context = ctx
	hover_cell = -1
	hover_cap = cap_at(x, y) if state.phase == .Play else -1
	if state.phase == .Play && y < STRIP_Y - 12 && hover_cap < 0 {hover_cell = cell_at(x, y)}
}

// QA: advance the game by secs in 60 Hz frames and draw, for a browser that is not running frames.
@(export)
qa_advance :: proc "c" (secs: f32) {
	context = ctx
	for t: f32 = 0; t < secs; t += 1.0 / 60 {tick(1.0 / 60)}
	draw()
	free_all(context.temp_allocator)
}

tick :: proc(dt: f32) {
	anim += dt
	flash_t = max(0, flash_t - dt)
	game.update(&state, dt)
	for s in game.take_sounds(&state) {play_sound(i32(s))}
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

// The camera follows the tank over the map: south of it, looking north and steeply down, standing back
// as far as the 8 by 6 board did (VIEW_W by VIEW_H cells fit between the HUD strips). It tracks the
// tank's picture, so it glides as the tank drives.
VIEW_W :: 8
VIEW_H :: 6
// The cells drawn and picked around the tank: enough to fill the screen.
SEE_X :: 8
SEE_NORTH :: 6
SEE_SOUTH :: 5

make_cam :: proc() -> Cam {
	f := V3{0, 0, -1}
	r := V3{1, 0, 0}
	dist := max(VIEW_W * focal / 290, VIEW_H * pitch_sin * focal / 150) + 1.2
	target := V3{state.px + 0.5, 0, state.pz + 0.5 + 0.25}
	pos := target - f * (dist * pitch_cos) + V3{0, dist * pitch_sin, 0}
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
	clipped: [24]V3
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
	flat: [48]f32
	for i in 0 ..< n {
		flat[i * 2], flat[i * 2 + 1] = project(clipped[i])
	}
	poly(&flat[0], i32(n), fill, fill_alpha, line_rgb, dashed)
}

fill_world_poly :: proc(pts: []V3, fill: u32, fill_alpha: f32, line_rgb: u32, dashed := false) {
	c: [16]V3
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

// Draws the faces of a box (8 world corners) that face the camera, filled so it hides what is behind.
// Bit 0 of a corner's index is the high x, bit 1 the high y, bit 2 the high z (before any turning).
draw_box :: proc(world: [8]V3, fill: u32, fill_alpha: f32, line_rgb: u32) {
	corners: [8]V3
	centre: V3
	for p, i in world {
		corners[i] = to_cam(p)
		centre += corners[i]
	}
	centre /= 8
	for face in BOX_FACES {
		q := [4]V3{corners[face[0]], corners[face[1]], corners[face[2]], corners[face[3]]}
		fc := (q[0] + q[1] + q[2] + q[3]) / 4
		n := fc - centre
		if n.x * fc.x + n.y * fc.y + n.z * fc.z >= 0 {continue} // facing away
		draw_cam_poly(q[:], fill, fill_alpha, line_rgb)
	}
}

aabb :: proc(lo, hi: V3) -> (c: [8]V3) {
	for i in 0 ..< 8 {
		c[i] = {lo.x if i & 1 == 0 else hi.x, lo.y if i & 2 == 0 else hi.y, lo.z if i & 4 == 0 else hi.z}
	}
	return
}

draw_world_box :: proc(lo, hi: V3, fill: u32, fill_alpha: f32, line_rgb: u32) {
	draw_box(aabb(lo, hi), fill, fill_alpha, line_rgb)
}

// A box from local (x0, z0) to (x1, z1), turned by deg clockwise (seen from above) about c. Local -z is
// north, the way a hull or gun at 0 degrees points.
turned_box :: proc(c: V3, y0, y1, x0, z0, x1, z1, deg: f32) -> (w: [8]V3) {
	a := deg * math.PI / 180
	ca, sa := math.cos(a), math.sin(a)
	for i in 0 ..< 8 {
		lx := x0 if i & 1 == 0 else x1
		lz := z0 if i & 4 == 0 else z1
		w[i] = {c.x + lx * ca - lz * sa, y0 if i & 2 == 0 else y1, c.z + lx * sa + lz * ca}
	}
	return
}

// --- The board and the tank ------------------------------------------------------------------

cell_centre :: proc(i: int) -> V3 {
	return {f32(i % game.GRID_W) + 0.5, 0, f32(i / game.GRID_W) + 0.5}
}

top_quad :: proc(i: int, inset: f32 = 0) -> [4]V3 {
	c := cell_centre(i)
	hw := TILE_W / 2 - inset
	y: f32 = TILE_H
	return {{c.x - hw, y, c.z - hw}, {c.x + hw, y, c.z - hw}, {c.x + hw, y, c.z + hw}, {c.x - hw, y, c.z + hw}}
}

// The cells around the tank worth drawing or picking, clamped to the map.
in_view :: proc() -> (x0, z0, x1, z1: int) {
	tx, tz := int(state.px + 0.5), int(state.pz + 0.5)
	return max(0, tx - SEE_X), max(0, tz - SEE_NORTH), min(game.GRID_W - 1, tx + SEE_X), min(game.GRID_H - 1, tz + SEE_SOUTH)
}

draw_map :: proc() {
	bw, bh := f32(game.GRID_W), f32(game.GRID_H)
	// A floor grid far below, around the camera, then the map's slab.
	cx, cz := int(cam.pos.x), int(state.pz)
	for k in cx - 18 ..= cx + 18 {
		x := f32(k)
		draw_world_line({x, -2.5, f32(cz - 14)}, {x, -2.5, f32(cz + 10)}, FLOOR_LINE)
	}
	for k in cz - 14 ..= cz + 10 {
		z := f32(k)
		draw_world_line({f32(cx - 18), -2.5, z}, {f32(cx + 18), -2.5, z}, FLOOR_LINE)
	}
	draw_world_box({-0.5, -0.25, -0.5}, {bw + 0.5, 0, bh + 0.5}, BG, 1, FURNITURE)
	// The tiles are flat, so any order paints right.
	x0, z0, x1, z1 := in_view()
	for z in z0 ..= z1 do for x in x0 ..= x1 {
		i := z * game.GRID_W + x
		c := cell_centre(i)
		draw_world_box({c.x - TILE_W / 2, 0, c.z - TILE_W / 2}, {c.x + TILE_W / 2, TILE_H, c.z + TILE_W / 2}, TILE_FILL, 1, TILE_LINE)
	}
	if hover_cell >= 0 {
		q := top_quad(hover_cell, 0.06)
		fill_world_poly(q[:], HILITE, 0, DIM, true)
	}
}

Part :: struct {
	box:   [8]V3,
	fill:  u32,
	alpha: f32,
	line:  u32,
	depth: f32,
}

// The tank: two treads and a hull turned to the way it drives; a turret block and its gun (Poips!' dead
// end: a block with one arm) turned on their own. Parts paint far to near.
draw_tank :: proc() {
	g := &state
	c := V3{g.px + 0.5, TILE_H, g.pz + 0.5}
	y := c.y
	hd, td := g.hull_deg, g.turret_deg
	parts: [6]Part
	parts[0] = {box = turned_box(c, y, y + 0.2, -0.38, -0.4, -0.24, 0.4, hd), fill = TILE_FILL, alpha = 1, line = TREAD}
	parts[1] = {box = turned_box(c, y, y + 0.2, 0.24, -0.4, 0.38, 0.4, hd), fill = TILE_FILL, alpha = 1, line = TREAD}
	parts[2] = {box = turned_box(c, y + 0.04, y + 0.24, -0.24, -0.34, 0.24, 0.34, hd), fill = CYAN, alpha = 0.35, line = CYAN}
	// A lamp on the hull's front, so the way it faces reads at a glance.
	parts[3] = {box = turned_box(c, y + 0.24, y + 0.28, -0.08, -0.34, 0.08, -0.26, hd), fill = AMBER, alpha = 0.9, line = AMBER}
	parts[4] = {box = turned_box(c, y + 0.24, y + 0.42, -0.17, -0.17, 0.17, 0.17, td), fill = MAGENTA, alpha = 0.5, line = MAGENTA}
	parts[5] = {box = turned_box(c, y + 0.29, y + 0.37, -0.06, -0.62, 0.06, -0.17, td), fill = MAGENTA, alpha = 0.85, line = MAGENTA}
	for &p in parts {
		m: V3
		for q in p.box {m += q}
		p.depth = to_cam(m / 8).z
	}
	for i in 1 ..< len(parts) {
		k := parts[i]
		j := i - 1
		for j >= 0 && parts[j].depth < k.depth {
			parts[j + 1] = parts[j]
			j -= 1
		}
		parts[j + 1] = k
	}
	for p in parts {draw_box(p.box, p.fill, p.alpha, p.line)}
}

// The tile whose face is under (x, y); -1 for none.
cell_at :: proc(x, y: f32) -> int {
	cam = make_cam()
	x0, z0, x1, z1 := in_view()
	for cz in z0 ..= z1 do for cx in x0 ..= x1 {
		i := cz * game.GRID_W + cx
		q := top_quad(i, -0.04) // the gap between tiles counts too
		px: [4][2]f32
		ok := true
		for p, j in q {
			cp := to_cam(p)
			if cp.z < NEAR {ok = false}
			px[j][0], px[j][1] = project(cp)
		}
		if ok && inside(px, x, y) {return i}
	}
	return -1
}

inside :: proc(q: [4][2]f32, x, y: f32) -> bool {
	pos, neg := false, false
	for i in 0 ..< 4 {
		a, b := q[i], q[(i + 1) % 4]
		cr := (b[0] - a[0]) * (y - a[1]) - (b[1] - a[1]) * (x - a[0])
		if cr > 0 {pos = true}
		if cr < 0 {neg = true}
	}
	return !(pos && neg)
}

// --- Screen ----------------------------------------------------------------------------------

STRIP_Y :: 187

Button :: struct {
	label: string,
	cmd:   game.Command,
}
BUTTONS := [2]Button{{"Space", .End_Turn}, {"N", .New}}
BUTTON_TEXT := [2]string{"end turn, lose MP", "start over"}

// On-screen keys: every control, where its key sits on the keyboard, in two panels over the map (the
// hull's on the left, the turret's on the right). Each can be clicked or tapped too.
Cap :: struct {
	label:   string,
	x, y, w: f32,
	cmd:     game.Command,
}
CAP :: 12 // a keycap's height (and a letter key's width)
PANEL_Y :: 16
CAPS := [?]Cap {
	{"W", 28, 30, CAP, .Forward},
	{"A", 15, 43, CAP, .Hull_Left},
	{"S", 28, 43, CAP, .Backward},
	{"D", 41, 43, CAP, .Hull_Right},
	{"Q", 263, 30, CAP, .Turret_Left},
	{"I", 280, 30, CAP, .Aim_North},
	{"E", 297, 30, CAP, .Turret_Right},
	{"J", 267, 43, CAP, .Aim_West},
	{"K", 280, 43, CAP, .Aim_South},
	{"L", 293, 43, CAP, .Aim_East},
}

cap_at :: proc(x, y: f32) -> int {
	for c, k in CAPS {
		if x >= c.x && x < c.x + c.w && y >= c.y && y < c.y + CAP {return k}
	}
	return -1
}

// Would this command do anything now? (Driving off the map or aiming where the gun already points is free
// and does nothing, so its key is drawn dim.)
usable :: proc(cmd: game.Command) -> bool {
	g := &state
	t := g.tank
	#partial switch cmd {
	case .Forward:
		return game.on_board(t.x + game.DX[t.hull], t.z + game.DZ[t.hull])
	case .Backward:
		return game.on_board(t.x - game.DX[t.hull], t.z - game.DZ[t.hull])
	case .Aim_North:
		return t.turret != 0
	case .Aim_East:
		return t.turret != 1
	case .Aim_South:
		return t.turret != 2
	case .Aim_West:
		return t.turret != 3
	}
	return true
}

draw :: proc() {
	clear_screen(BG)
	cam = make_cam()
	draw_map()
	draw_tank()
	switch state.phase {
	case .Title:
		draw_title()
	case .Play:
		draw_hud()
	}
}

panel :: proc(x0, y0, x1, y1: f32) {
	pts := [8]f32{x0, y0, x1, y0, x1, y1, x0, y1}
	poly(&pts[0], 4, BG, 0.88, FURNITURE, false)
}

band :: proc(y0, y1: f32) {
	pts := [8]f32{0, y0, W, y0, W, y1, 0, y1}
	poly(&pts[0], 4, BG, 1, BG, false)
}

draw_hud :: proc() {
	g := &state
	band(0, 12)
	band(STRIP_Y - 12, H)
	draw_text(4, 9, fmt.tprintf("TURN %d", g.turn), TEXT, 1, false)
	// The MP left this turn as pips, then the count.
	for k in 0 ..< game.MP_PER_TURN {
		x := f32(52 + k * 8)
		pts := [8]f32{x, 3, x + 6, 3, x + 6, 9, x, 9}
		full := k < g.mp
		poly(&pts[0], 4, AMBER, 0.9 if full else 0, AMBER if full else FLOOR_LINE, false)
	}
	draw_text(f32(54 + game.MP_PER_TURN * 8), 9, fmt.tprintf("MP %d", g.mp), AMBER, 1, false)
	draw_text(W / 2, 9, fmt.tprintf("HULL %s", game.DIR_NAMES[g.tank.hull]), CYAN, 1, true)
	draw_text(W - 4, 9, fmt.tprintf("TURRET %s", game.DIR_NAMES[g.tank.turret]), MAGENTA, 1, false)
	draw_text(W / 2, STRIP_Y - 4, game.status(g), DIM, 1, true)
	bw := f32(W) / f32(len(BUTTONS))
	for b, i in BUTTONS {
		x := bw * f32(i)
		pts := [8]f32{x + 2, STRIP_Y, x + bw - 2, STRIP_Y, x + bw - 2, H - 1, x + 2, H - 1}
		poly(&pts[0], 4, BG, 1, FLOOR_LINE, false)
		kw: f32 = 30 if len(b.label) > 1 else CAP
		keycap(x + 6, STRIP_Y + 1, kw, b.label, b.cmd, AMBER)
		draw_text(x + 12 + kw, H - 4, BUTTON_TEXT[i], DIM, 1, false)
	}
	draw_key_panels()
}

// One key: a box with its letter. Lit for a moment when used, brighter under the pointer, dim when it
// would do nothing now.
keycap :: proc(x, y, w: f32, label: string, cmd: game.Command, rgb: u32, hovered := false, on := false) {
	lit := flash_t > 0 && flash_cmd == cmd
	edge, ink := rgb, rgb
	if !usable(cmd) && !on {edge, ink = FLOOR_LINE, FLOOR_LINE}
	fill_alpha: f32 = 0
	if on {fill_alpha = 0.35}
	if hovered {fill_alpha, edge = 0.2, HILITE}
	if lit {fill_alpha, edge, ink = 0.8, HILITE, BG}
	pts := [8]f32{x, y, x + w, y, x + w, y + CAP - 1, x, y + CAP - 1}
	poly(&pts[0], 4, rgb, fill_alpha, edge, false)
	draw_text(x + w / 2, y + 9, label, ink, 1, true)
}

draw_key_panels :: proc() {
	g := &state
	panel(3, PANEL_Y, 67, 82)
	draw_text(35, PANEL_Y + 9, "HULL", CYAN, 1, true)
	panel(253, PANEL_Y, 317, 82)
	draw_text(285, PANEL_Y + 9, "TURRET", MAGENTA, 1, true)
	for c, k in CAPS {
		rgb: u32 = CYAN if k < 4 else MAGENTA
		// The pointing key for the way the gun points now is filled in, so the keys show the aim.
		on := false
		#partial switch c.cmd {
		case .Aim_North:
			on = g.tank.turret == 0
		case .Aim_East:
			on = g.tank.turret == 1
		case .Aim_South:
			on = g.tank.turret == 2
		case .Aim_West:
			on = g.tank.turret == 3
		}
		keycap(c.x, c.y, c.w, c.label, c.cmd, rgb, hover_cap == k, on)
	}
	draw_text(35, 65, "W S drive", DIM, 1, true)
	draw_text(35, 74, "A D turn", DIM, 1, true)
	draw_text(285, 65, "Q E turn", DIM, 1, true)
	draw_text(285, 74, "IJKL point", DIM, 1, true)
}

draw_title :: proc() {
	panel(30, 40, W - 30, 162)
	draw_text(W / 2, 66, "TANK ON A GRID", AMBER, 2, true)
	draw_text(W / 2, 82, fmt.tprintf("%d MP a turn. Every move costs 1 MP.", game.MP_PER_TURN), TEXT, 1, true)
	draw_text(W / 2, 96, "Up and Down drive  Left and Right turn the hull", DIM, 1, true)
	draw_text(W / 2, 106, "Q and E turn the turret  IJKL point it", DIM, 1, true)
	draw_text(W / 2, 116, "Click to drive or turn  right click to aim", DIM, 1, true)
	draw_text(W / 2, 126, "Space ends the turn  N starts over", DIM, 1, true)
	draw_text(W / 2, 146, "Press Space or click to start", HILITE if int(anim * 2) % 2 == 0 else TEXT, 1, true)
}
