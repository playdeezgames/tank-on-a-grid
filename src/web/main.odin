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
	random_seed :: proc() -> f64 ---
	// Kept between visits in localStorage: 0 the key panels hidden (1) or shown (0).
	load_flag :: proc(which: i32) -> i32 ---
	save_flag :: proc(which, value: i32) ---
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
WATER_FILL :: 0x0a2440
WATER_LINE :: 0x2a6fb8
RIPPLE :: 0x4f9ad8
LEAF_FILL :: 0x0f3a1f
LEAF_LINE :: 0x3fa866
WOOD_FILL :: 0x1a140a
WOOD_LINE :: 0x9a7438
RED :: 0xff5a4a // enemy hulls
ORANGE :: 0xff9a3a // enemy turrets
ROAD_FILL :: 0x2b2a1e
ROAD_EDGE :: 0x6a6040
ROAD_MARK :: 0xb8a66a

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
show_keys := true // the HULL and TURRET key panels; H shows or hides them

// Shows or hides the key panels, and remembers it.
@(export)
toggle_keys :: proc "c" () {
	context = ctx
	show_keys = !show_keys
	save_flag(0, 0 if show_keys else 1)
	play_sound(i32(game.Sound.Step))
}
flash_cmd: game.Command
flash_t: f32 // seconds the key just used stays lit on screen

// Every command goes through here, so its keycap on screen lights up.
send :: proc(cmd: game.Command) {
	if state.phase == .Play {flash_cmd, flash_t = cmd, 0.25}
	game.press(&state, cmd)
}

main :: proc() {
	ctx = context
	state = game.new_game(u64(random_seed()))
	show_keys = load_flag(0) == 0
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
		if b == len(BUTTONS) - 1 {
			toggle_keys()
		} else if b >= 0 && b < len(BUTTONS) {
			send(BUTTONS[b].cmd)
		}
		return
	}
	if k := cap_at(x, y); k >= 0 {
		send(CAPS[k].cmd)
		return
	}
	if button == 1 {
		send(.Fire) // the middle button fires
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

// QA: moves live enemy k to (dx, dz) cells from the tank, facing d, clearing that cell; returns whether.
@(export)
qa_place_enemy :: proc "c" (k, dx, dz, d: i32) -> bool {
	context = ctx
	g := &state
	x, z := g.tank.x + int(dx), g.tank.z + int(dz)
	if int(k) >= g.n_enemies || !game.on_board(x, z) {return false}
	game.set(g, x, z, .Grass)
	e := &g.enemies[k]
	e.tank = {x = x, z = z, hull = int(d), turret = int(d)}
	e.alive = true
	game.snap_enemy(e)
	return true
}

// QA: puts the tank on the road cell nearest it, facing along the road; returns the cell, -1 none.
@(export)
qa_to_road :: proc "c" () -> i32 {
	context = ctx
	g := &state
	best, best_d := -1, max(int)
	for i in 0 ..< game.MAP_CELLS {
		if g.cells[i] != .Road {continue}
		dx, dz := i % game.GRID_W - g.tank.x, i / game.GRID_W - g.tank.z
		if d := dx * dx + dz * dz; d < best_d {best, best_d = i, d}
	}
	if best < 0 {return -1}
	g.tank.x, g.tank.z = best % game.GRID_W, best / game.GRID_W
	for d in 0 ..< 4 {
		j := game.road_step(g, best, d)
		if j >= 0 && game.road_like(g.cells[j]) {
			g.tank.hull, g.tank.turret = d, d
			break
		}
	}
	game.snap(g)
	return i32(best)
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
// until every cell a shell can reach (game.SHOT_RANGE, up, down and sideways) shows between the HUD strips,
// so nothing fires from off screen; change the two together. It tracks the
// tank's picture, so it glides as the tank drives.
VIEW_W :: 8
VIEW_H :: 9.5
// The cells drawn and picked around the tank: enough to fill the screen.
SEE_X :: 13
SEE_NORTH :: 8
SEE_SOUTH :: 7

make_cam :: proc() -> Cam {
	f := V3{0, 0, -1}
	r := V3{1, 0, 0}
	dist := max(VIEW_W * focal / 290, VIEW_H * pitch_sin * focal / 150) + 1.2
	target := V3{state.px + 0.5, 0, state.pz + 0.5 + 0.7}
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
		draw_ground(z * game.GRID_W + x)
	}
	if hover_cell >= 0 {
		q := top_quad(hover_cell, 0.06)
		fill_world_poly(q[:], HILITE, 0, DIM, true)
	}
}

// A cell's ground: a grass tile, or water sunk below the tiles (with a ripple), or water with a bridge's
// deck and rails across it, the long way over the river.
draw_ground :: proc(i: int) {
	c := cell_centre(i)
	t := state.cells[i]
	if t == .Grass || t == .Tree || t == .Road {
		draw_world_box({c.x - TILE_W / 2, 0, c.z - TILE_W / 2}, {c.x + TILE_W / 2, TILE_H, c.z + TILE_W / 2}, TILE_FILL, 1, TILE_LINE)
		if t == .Road {draw_road(i)}
		return
	}
	draw_world_box({c.x - 0.5, -0.12, c.z - 0.5}, {c.x + 0.5, -0.06, c.z + 0.5}, WATER_FILL, 1, WATER_FILL)
	wave := 0.18 * math.sin(anim * 1.6 + c.x * 1.3 + c.z * 0.7)
	draw_world_line({c.x - 0.3 + wave, -0.06, c.z - 0.15}, {c.x + 0.05 + wave, -0.06, c.z - 0.15}, RIPPLE)
	draw_world_line({c.x - 0.05 - wave, -0.06, c.z + 0.2}, {c.x + 0.3 - wave, -0.06, c.z + 0.2}, WATER_LINE)
	if t != .Bridge {return}
	deg: f32 = 90 if game.spans_east_west(&state, i) else 0
	draw_box(turned_box(c, -0.02, TILE_H, -0.34, -0.5, 0.34, 0.5, deg), WOOD_FILL, 1, WOOD_LINE)
	for side in ([2]f32{-0.34, 0.28}) {
		draw_box(turned_box(c, TILE_H, TILE_H + 0.1, side, -0.5, side + 0.06, 0.5, deg), WOOD_FILL, 1, WOOD_LINE)
	}
}

// A road on a tile: a hub, and an arm out to each side where the road goes on (to more road, or onto a
// bridge the way it spans), with a dashed middle line; Poips!' pipes, flat.
ROAD_HALF :: 0.24

draw_road :: proc(i: int) {
	c := cell_centre(i)
	y: f32 = TILE_H + 0.005
	arms: [4]bool
	n := 0
	for d in 0 ..< 4 {
		j := game.road_step(&state, i, d)
		if j >= 0 && (state.cells[j] == .Road || state.cells[j] == .Bridge) {
			arms[d] = true
			n += 1
		}
	}
	hub := [4]V3{{c.x - ROAD_HALF, y, c.z - ROAD_HALF}, {c.x + ROAD_HALF, y, c.z - ROAD_HALF}, {c.x + ROAD_HALF, y, c.z + ROAD_HALF}, {c.x - ROAD_HALF, y, c.z + ROAD_HALF}}
	fill_world_poly(hub[:], ROAD_FILL, 1, ROAD_FILL)
	for d in 0 ..< 4 {
		if !arms[d] {continue}
		dx, dz := f32(game.DX[d]), f32(game.DZ[d])
		// The arm: across the road's width, from the hub's edge to the tile's edge.
		px, pz := -dz, dx // across
		a := V3{c.x + dx * ROAD_HALF, y, c.z + dz * ROAD_HALF}
		b := V3{c.x + dx * 0.5, y, c.z + dz * 0.5}
		q := [4]V3{a + {px, 0, pz} * ROAD_HALF, b + {px, 0, pz} * ROAD_HALF, b - {px, 0, pz} * ROAD_HALF, a - {px, 0, pz} * ROAD_HALF}
		fill_world_poly(q[:], ROAD_FILL, 1, ROAD_FILL)
		draw_world_line(q[0], q[1], ROAD_EDGE)
		draw_world_line(q[2], q[3], ROAD_EDGE)
		draw_world_line({c.x + dx * 0.12, y, c.z + dz * 0.12}, {c.x + dx * 0.36, y, c.z + dz * 0.36}, ROAD_MARK)
	}
	// The hub's sides with no arm are road edges.
	for d in 0 ..< 4 {
		if arms[d] {continue}
		draw_world_line(hub[d], hub[(d + 1) % 4], ROAD_EDGE)
	}
	if n == 0 {draw_world_line({c.x - 0.1, y, c.z}, {c.x + 0.1, y, c.z}, ROAD_MARK)}
}

// A tree: a trunk and three tiers of leaves, narrowing upward.
draw_tree :: proc(i: int) {
	c := cell_centre(i)
	draw_world_box({c.x - 0.07, TILE_H, c.z - 0.07}, {c.x + 0.07, 0.3, c.z + 0.07}, WOOD_FILL, 1, WOOD_LINE)
	tiers := [3][3]f32{{0.38, 0.26, 0.52}, {0.27, 0.52, 0.76}, {0.15, 0.76, 0.98}}
	for tr in tiers {
		draw_world_box({c.x - tr[0], tr[1], c.z - tr[0]}, {c.x + tr[0], tr[2], c.z + tr[0]}, LEAF_FILL, 1, LEAF_LINE)
	}
}

// Trees, pick-ups and tanks, row by row from the far side, so nearer things paint over farther ones; then
// the shells and their bursts.
draw_things :: proc() {
	g := &state
	x0, z0, x1, z1 := in_view()
	tank_row := int(g.pz + 0.5)
	for z in z0 ..= z1 {
		for x in x0 ..= x1 {
			i := z * game.GRID_W + x
			if g.cells[i] == .Tree || game.falling_tree(g, i) {draw_tree(i)}
			if g.items[i] != .None {draw_item(i, g.items[i])}
		}
		for k in 0 ..< g.n_enemies {
			e := &g.enemies[k]
			if (e.alive || game.dying_enemy(g, k)) && int(e.pz + 0.5) == z {
				draw_tank(e.px, e.pz, e.hull_deg, e.turret_deg, RED, ORANGE, HILITE)
			}
		}
		if z == tank_row {draw_tank(g.px, g.pz, g.hull_deg, g.turret_deg, CYAN, MAGENTA, AMBER)}
	}
	for s in g.shots {
		dir := V3{f32(game.DX[s.dir]), 0, f32(game.DZ[s.dir])}
		base := V3{s.from.x + 0.5, 0.33 + TILE_H, s.from.y + 0.5}
		if s.live && s.t >= 0 {
			p := base + dir * min(max(s.t, 0.6), s.len)
			draw_world_box(p - 0.06, p + 0.06, AMBER, 1, HILITE)
		} else if !s.live && s.burst_t > 0 {
			p := base + dir * s.len
			grow: f32 = 2.2 if s.kill >= 0 || s.hit_you else 1.4
			rgb: u32 = RED if s.hit_you else ORANGE if s.kill >= 0 else AMBER
			r := 0.15 + (0.35 - s.burst_t) * grow
			draw_world_box({p.x - r, TILE_H, p.z - r}, {p.x + r, TILE_H + r, p.z + r}, rgb, s.burst_t * 1.5, rgb)
		}
	}
}

// A fuel can (cyan, the hull's colour: fuel drives the hull) or an ammo crate (magenta, the gun's, with
// three amber shell tips), bobbing a little.
draw_item :: proc(i: int, item: game.Item) {
	c := cell_centre(i)
	bob := 0.03 * math.sin(anim * 3 + c.x + c.z)
	y := TILE_H + 0.02 + bob
	switch item {
	case .None:
	case .Fuel:
		draw_world_box({c.x - 0.14, y, c.z - 0.09}, {c.x + 0.14, y + 0.34, c.z + 0.09}, CYAN, 0.3, CYAN)
		draw_world_box({c.x + 0.04, y + 0.34, c.z - 0.04}, {c.x + 0.11, y + 0.41, c.z + 0.03}, CYAN, 0.8, CYAN)
	case .Ammo:
		draw_world_box({c.x - 0.24, y, c.z - 0.15}, {c.x + 0.24, y + 0.16, c.z + 0.15}, MAGENTA, 0.3, MAGENTA)
		for k in -1 ..= 1 {
			x := c.x + f32(k) * 0.13
			draw_world_box({x - 0.04, y + 0.16, c.z - 0.04}, {x + 0.04, y + 0.27, c.z + 0.04}, AMBER, 0.8, AMBER)
		}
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
draw_tank :: proc(px, pz, hd, td: f32, hull_rgb, gun_rgb, lamp_rgb: u32) {
	c := V3{px + 0.5, TILE_H, pz + 0.5}
	y := c.y
	parts: [6]Part
	parts[0] = {box = turned_box(c, y, y + 0.2, -0.38, -0.4, -0.24, 0.4, hd), fill = TILE_FILL, alpha = 1, line = TREAD}
	parts[1] = {box = turned_box(c, y, y + 0.2, 0.24, -0.4, 0.38, 0.4, hd), fill = TILE_FILL, alpha = 1, line = TREAD}
	parts[2] = {box = turned_box(c, y + 0.04, y + 0.24, -0.24, -0.34, 0.24, 0.34, hd), fill = hull_rgb, alpha = 0.35, line = hull_rgb}
	// A lamp on the hull's front, so the way it faces reads at a glance.
	parts[3] = {box = turned_box(c, y + 0.24, y + 0.28, -0.08, -0.34, 0.08, -0.26, hd), fill = lamp_rgb, alpha = 0.9, line = lamp_rgb}
	parts[4] = {box = turned_box(c, y + 0.24, y + 0.42, -0.17, -0.17, 0.17, 0.17, td), fill = gun_rgb, alpha = 0.5, line = gun_rgb}
	parts[5] = {box = turned_box(c, y + 0.29, y + 0.37, -0.06, -0.62, 0.06, -0.17, td), fill = gun_rgb, alpha = 0.85, line = gun_rgb}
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
// The last button is H, which shows or hides the key panels (not a game command).
BUTTONS := [3]Button{{"Space", .End_Turn}, {"N", .New}, {"H", .Start}}
BUTTON_TEXT := [3]string{"end turn", "new map", "keys"}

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
	{"F fire", 267, 56, 37, .Fire},
}

cap_at :: proc(x, y: f32) -> int {
	if !show_keys {return -1}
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
	case .Fire:
		return g.ammo > 0
	case .Hull_Left, .Hull_Right:
		return g.fuel > 0
	case .Forward:
		if g.fuel <= 0 {return false}
		return game.on_board(t.x + game.DX[t.hull], t.z + game.DZ[t.hull])
	case .Backward:
		if g.fuel <= 0 {return false}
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
	draw_things()
	switch state.phase {
	case .Title:
		draw_title()
	case .Play:
		draw_hud()
	case .Won, .Lost:
		draw_hud()
		draw_end()
	}
}

draw_end :: proc() {
	g := &state
	won := g.phase == .Won
	panel(60, 56, W - 60, 140)
	draw_text(W / 2, 78, "VICTORY" if won else "DESTROYED", AMBER if won else RED, 2, true)
	draw_text(W / 2, 96, "Every enemy tank is gone." if won else "Your armor is gone.", TEXT, 1, true)
	draw_text(W / 2, 108, fmt.tprintf("Turns %d   Enemies destroyed %d of %d", g.turn, g.kills, g.n_enemies), DIM, 1, true)
	draw_text(W / 2, 128, "Space or N: a new map", HILITE if int(anim * 2) % 2 == 0 else TEXT, 1, true)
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
	// A pip an MP: full, half (the left half filled) or empty.
	for k in 0 ..< game.MP_PER_TURN {
		x := f32(52 + k * 8)
		halves := clamp(g.mp - k * game.HALVES, 0, game.HALVES)
		pts := [8]f32{x, 3, x + 6, 3, x + 6, 9, x, 9}
		poly(&pts[0], 4, AMBER, 0.9 if halves == game.HALVES else 0, AMBER if halves > 0 else FLOOR_LINE, false)
		if halves == 1 {
			left := [8]f32{x, 3, x + 3, 3, x + 3, 9, x, 9}
			poly(&left[0], 4, AMBER, 0.9, AMBER, false)
		}
	}
	mp := g.mp / game.HALVES
	mp_text := fmt.tprintf("MP %d.5", mp) if g.mp % game.HALVES != 0 else fmt.tprintf("MP %d", mp)
	draw_text(f32(54 + game.MP_PER_TURN * 8), 9, mp_text, AMBER, 1, false)
	// Supplies: red when low (a blink when out).
	low :: proc(v, warn: int, rgb: u32) -> u32 {
		if v == 0 {return RED if int(anim * 3) % 2 == 0 else BG}
		return RED if v <= warn else rgb
	}
	draw_text(114, 9, fmt.tprintf("FUEL %d", g.fuel), low(g.fuel, 5, CYAN), 1, false)
	draw_text(160, 9, fmt.tprintf("SHELLS %d", g.ammo), low(g.ammo, 2, MAGENTA), 1, false)
	draw_text(216, 9, fmt.tprintf("ARMOR %d", g.armor), low(g.armor, 1, TEXT), 1, false)
	draw_text(W - 4, 9, fmt.tprintf("FOES %d", game.enemies_left(g)), RED, 1, false)
	draw_text(W / 2, STRIP_Y - 4, game.status(g), DIM, 1, true)
	bw := f32(W) / f32(len(BUTTONS))
	for b, i in BUTTONS {
		x := bw * f32(i)
		pts := [8]f32{x + 2, STRIP_Y, x + bw - 2, STRIP_Y, x + bw - 2, H - 1, x + 2, H - 1}
		poly(&pts[0], 4, BG, 1, FLOOR_LINE, false)
		kw: f32 = 30 if len(b.label) > 1 else CAP
		text := BUTTON_TEXT[i]
		if i == len(BUTTONS) - 1 {
			keycap(x + 6, STRIP_Y + 1, kw, b.label, .Start, AMBER, on = show_keys)
			text = "hide keys" if show_keys else "show keys"
		} else {
			keycap(x + 6, STRIP_Y + 1, kw, b.label, b.cmd, AMBER)
		}
		draw_text(x + 12 + kw, H - 4, text, DIM, 1, false)
	}
	if show_keys {draw_key_panels()}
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
	panel(3, PANEL_Y, 67, 92)
	draw_text(35, PANEL_Y + 9, "HULL", CYAN, 1, true)
	panel(253, PANEL_Y, 317, 92)
	draw_text(285, PANEL_Y + 9, "TURRET", MAGENTA, 1, true)
	for c, k in CAPS {
		rgb: u32 = CYAN if k < 4 else MAGENTA
		if c.cmd == .Fire {rgb = AMBER}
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
	draw_text(35, 68, "W S drive", DIM, 1, true)
	draw_text(35, 78, "A D turn", DIM, 1, true)
	draw_text(285, 79, "Q E turn", DIM, 1, true)
	draw_text(285, 88, "IJKL point", DIM, 1, true)
}

draw_title :: proc() {
	panel(22, 22, W - 22, 180)
	draw_text(W / 2, 44, "TANK ON A GRID", AMBER, 2, true)
	draw_text(W / 2, 58, fmt.tprintf("Destroy the %d enemy tanks.", game.ENEMY_COUNT), RED, 1, true)
	draw_text(W / 2, 70, fmt.tprintf("%d MP a turn. Every action 1 MP; road moves 1/2.", game.MP_PER_TURN), TEXT, 1, true)
	draw_text(W / 2, 84, "Up and Down drive  Left and Right turn the hull", DIM, 1, true)
	draw_text(W / 2, 94, "Q and E turn the turret  IJKL point it", DIM, 1, true)
	draw_text(W / 2, 104, "F fires: shells fell trees and stop tanks", DIM, 1, true)
	draw_text(W / 2, 114, "Driving burns fuel; cyan cans refill it", DIM, 1, true)
	draw_text(W / 2, 124, "Magenta crates hold shells. Bridges cross rivers", DIM, 1, true)
	draw_text(W / 2, 134, "Click drive  right click aim  middle fire", DIM, 1, true)
	draw_text(W / 2, 144, "Space ends the turn  N new map  H keys", DIM, 1, true)
	draw_text(W / 2, 166, "Press Space or click to start", HILITE if int(anim * 2) % 2 == 0 else TEXT, 1, true)
}
