// Rules and state for Tank on a Grid: a tank on a map (GRID_W by GRID_H cells) spending movement points (MP) each turn to drive,
// turn its hull and aim its turret, the turret apart from the hull. No JS here; the browser layer in
// src/web draws it in wireframe 3D (Poips!' look) and routes input.
package game

GRID_W :: 32
GRID_H :: 32

// MP the tank has each turn. Every action costs 1 MP (the user, December 12, 2026): a quarter turn of the
// hull, a cell forward, a cell back, or pointing the turret any way at all.
MP_PER_TURN :: 3
MP_COST :: 1

// Directions: 0 north (up the screen; the camera looks north), 1 east, 2 south, 3 west.
DX := [4]int{0, 1, 0, -1}
DZ := [4]int{-1, 0, 1, 0}
DIR_NAMES := [4]string{"north", "east", "south", "west"}

Phase :: enum u8 {
	Title,
	Play,
}

// Order matches the page's command constants (web/index.html).
Command :: enum u8 {
	Forward,
	Backward,
	Hull_Left, // anticlockwise, seen from above
	Hull_Right, // clockwise
	Turret_Left,
	Turret_Right,
	Aim_North,
	Aim_East,
	Aim_South,
	Aim_West,
	End_Turn,
	Start,
	New,
}

// Order matches SOUNDS in web/index.html.
Sound :: enum u8 {
	Step,
	Bump,
	Drive,
	Turret,
	Start,
	Hull,
	Turn_Over,
}

Tank :: struct {
	x, z:   int,
	hull:   int, // the way the hull faces; forward is this way
	turret: int, // the way the gun points, in the world: neither driving nor turning the hull moves it
}

NOTE_SECS :: 3.0
DRIVE_SPEED :: 6.0 // cells a second, in the picture
TURN_SPEED :: 720.0 // degrees a second, in the picture

Game :: struct {
	phase:      Phase,
	tank:       Tank,
	turn:       int, // the turn now, from 1
	mp:         int, // MP left this turn
	new_armed:  bool,
	note:       string,
	note_t:     f32,
	// The picture catches up with the rules: where the tank is drawn and how its parts are turned.
	px, pz:     f32,
	hull_deg:   f32,
	turret_deg: f32,
	sounds:     [16]Sound,
	n_sounds:   int,
}

new_game :: proc() -> Game {
	g: Game
	reset(&g)
	g.phase = .Title
	return g
}

// The tank in the middle of the board, hull and turret facing north, on turn 1 with full MP.
reset :: proc(g: ^Game) {
	g.tank = {x = GRID_W / 2, z = GRID_H / 2}
	g.turn, g.mp = 1, MP_PER_TURN
	g.new_armed = false
	g.note, g.note_t = "", 0
	snap(g)
}

// Puts the picture where the rules are.
snap :: proc(g: ^Game) {
	g.px, g.pz = f32(g.tank.x), f32(g.tank.z)
	g.hull_deg = f32(g.tank.hull) * 90
	g.turret_deg = f32(g.tank.turret) * 90
}

on_board :: proc(x, z: int) -> bool {return x >= 0 && x < GRID_W && z >= 0 && z < GRID_H}

sound :: proc(g: ^Game, s: Sound) {
	if g.n_sounds < len(g.sounds) {
		g.sounds[g.n_sounds] = s
		g.n_sounds += 1
	}
}

take_sounds :: proc(g: ^Game) -> []Sound {
	n := g.n_sounds
	g.n_sounds = 0
	return g.sounds[:n]
}

say :: proc(g: ^Game, s: string) {
	g.note, g.note_t = s, NOTE_SECS
}

// Has this turn moved anything yet, or any turn before it?
moved :: proc(g: ^Game) -> bool {return g.turn > 1 || g.mp < MP_PER_TURN}

press :: proc(g: ^Game, cmd: Command) {
	if g.phase == .Title {
		g.phase = .Play
		sound(g, .Start)
		return
	}
	if cmd != .New {g.new_armed = false}
	switch cmd {
	case .Forward:
		drive(g, false)
	case .Backward:
		drive(g, true)
	case .Hull_Left:
		turn_hull(g, false)
	case .Hull_Right:
		turn_hull(g, true)
	case .Turret_Left:
		aim(g, (g.tank.turret + 3) % 4)
	case .Turret_Right:
		aim(g, (g.tank.turret + 1) % 4)
	case .Aim_North:
		aim(g, 0)
	case .Aim_East:
		aim(g, 1)
	case .Aim_South:
		aim(g, 2)
	case .Aim_West:
		aim(g, 3)
	case .End_Turn:
		end_turn(g)
	case .Start:
	case .New:
		if g.new_armed || !moved(g) {
			reset(g)
			g.phase = .Title
			sound(g, .Step)
		} else {
			g.new_armed = true
			sound(g, .Bump)
			say(g, "Press N again to start over.")
		}
	}
}

// Takes the cost of an action; the turn ends by itself when the MP are gone.
spend :: proc(g: ^Game) {
	g.mp -= MP_COST
	if g.mp <= 0 {end_turn(g)}
}

// The next turn, with full MP. Ending early throws away what was left.
end_turn :: proc(g: ^Game) {
	g.turn += 1
	g.mp = MP_PER_TURN
	sound(g, .Turn_Over)
}

// One cell forward (the way the hull faces) or back, for 1 MP. The hull and turret keep their ways. The
// map's edge stops the tank, and a stop costs nothing.
drive :: proc(g: ^Game, backward: bool) {
	d := (g.tank.hull + 2) % 4 if backward else g.tank.hull
	x, z := g.tank.x + DX[d], g.tank.z + DZ[d]
	if !on_board(x, z) {
		sound(g, .Bump)
		say(g, "The edge of the map.")
		return
	}
	g.tank.x, g.tank.z = x, z
	sound(g, .Drive)
	spend(g)
}

// A quarter turn of the hull in place, for 1 MP. The turret keeps pointing where it was.
turn_hull :: proc(g: ^Game, clockwise: bool) {
	g.tank.hull = (g.tank.hull + (1 if clockwise else 3)) % 4
	sound(g, .Hull)
	spend(g)
}

// Points the turret at d, any way at all, for 1 MP; already pointing there costs nothing.
aim :: proc(g: ^Game, d: int) {
	if d == g.tank.turret {
		sound(g, .Bump)
		say(g, "The turret already points that way.")
		return
	}
	g.tank.turret = d
	sound(g, .Turret)
	spend(g)
}

// The way from the tank to cell (x, z), along the longer axis; -1 for the tank's own cell.
toward :: proc(g: ^Game, x, z: int) -> int {
	dx, dz := x - g.tank.x, z - g.tank.z
	if dx == 0 && dz == 0 {return -1}
	if abs(dx) >= abs(dz) {return 1 if dx > 0 else 3}
	return 2 if dz > 0 else 0
}

// A click on cell (x, z). To drive: a cell ahead drives forward, one behind backs up, one to a side turns
// the hull toward it. To aim (the right button): the turret points at it.
click :: proc(g: ^Game, x, z: int, to_aim: bool) {
	if g.phase != .Play {
		press(g, .Start)
		return
	}
	d := toward(g, x, z)
	if d < 0 {return}
	g.new_armed = false
	if to_aim {
		aim(g, d)
		return
	}
	switch (d - g.tank.hull + 4) % 4 {
	case 0:
		drive(g, false)
	case 2:
		drive(g, true)
	case 1:
		turn_hull(g, true)
	case 3:
		turn_hull(g, false)
	}
}

// Moves value toward target by at most step; angles in degrees go the short way round.
approach :: proc(value, target, step: f32) -> f32 {
	if value < target {return min(target, value + step)}
	return max(target, value - step)
}

approach_angle :: proc(value, target, step: f32) -> f32 {
	diff := target - value
	for diff > 180 {diff -= 360}
	for diff <= -180 {diff += 360}
	if abs(diff) <= step {return target}
	v := value + (step if diff > 0 else -step)
	for v < 0 {v += 360}
	for v >= 360 {v -= 360}
	return v
}

update :: proc(g: ^Game, dt: f32) {
	g.note_t = max(0, g.note_t - dt)
	g.px = approach(g.px, f32(g.tank.x), DRIVE_SPEED * dt)
	g.pz = approach(g.pz, f32(g.tank.z), DRIVE_SPEED * dt)
	g.hull_deg = approach_angle(g.hull_deg, f32(g.tank.hull) * 90, TURN_SPEED * dt)
	g.turret_deg = approach_angle(g.turret_deg, f32(g.tank.turret) * 90, TURN_SPEED * dt)
}

// The bottom line.
status :: proc(g: ^Game) -> string {
	if g.note_t > 0 {return g.note}
	if g.new_armed {return "Press N again to start over."}
	return "Every move costs 1 MP. Arrows drive too."
}
