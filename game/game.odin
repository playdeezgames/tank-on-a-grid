// Rules and state for Tank on a Grid: a tank driven one cell a turn, its turret aimed on its own. No JS
// here; the browser layer in src/web draws it in wireframe 3D (Poips!' look) and routes input.
package game

GRID_W :: 8
GRID_H :: 6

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
	Up,
	Down,
	Left,
	Right,
	Turret_Left, // anticlockwise
	Turret_Right, // clockwise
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
}

Tank :: struct {
	x, z:   int,
	hull:   int, // the way the hull faces: the way it last drove
	turret: int, // the way the gun points, in the world: driving does not turn it
}

NOTE_SECS :: 3.0
DRIVE_SPEED :: 6.0 // cells a second, in the picture
TURN_SPEED :: 720.0 // degrees a second, in the picture

Game :: struct {
	phase:      Phase,
	tank:       Tank,
	turns:      int,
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

// The tank in the middle of the board, hull and turret facing north.
reset :: proc(g: ^Game) {
	g.tank = {x = GRID_W / 2, z = GRID_H / 2}
	g.turns = 0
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

press :: proc(g: ^Game, cmd: Command) {
	if g.phase == .Title {
		g.phase = .Play
		sound(g, .Start)
		return
	}
	if cmd != .New {g.new_armed = false}
	switch cmd {
	case .Up:
		drive(g, 0)
	case .Right:
		drive(g, 1)
	case .Down:
		drive(g, 2)
	case .Left:
		drive(g, 3)
	case .Turret_Left:
		turn_turret(g, false)
	case .Turret_Right:
		turn_turret(g, true)
	case .Start:
	case .New:
		if g.new_armed || g.turns == 0 {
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

// One turn: the tank drives one cell the way d points, and the hull swings round to face it. The turret
// keeps pointing where it was. The edge of the board stops it, and a stop costs no turn.
drive :: proc(g: ^Game, d: int) {
	x, z := g.tank.x + DX[d], g.tank.z + DZ[d]
	if !on_board(x, z) {
		sound(g, .Bump)
		say(g, "The edge of the board.")
		return
	}
	g.tank.x, g.tank.z = x, z
	g.tank.hull = d
	g.turns += 1
	sound(g, .Drive)
}

// One turn: the turret turns a quarter, clockwise (seen from above) or back.
turn_turret :: proc(g: ^Game, clockwise: bool) {
	g.tank.turret = (g.tank.turret + (1 if clockwise else 3)) % 4
	g.turns += 1
	sound(g, .Turret)
}

// The way from the tank to cell (x, z), along the longer axis; -1 for the tank's own cell.
toward :: proc(g: ^Game, x, z: int) -> int {
	dx, dz := x - g.tank.x, z - g.tank.z
	if dx == 0 && dz == 0 {return -1}
	if abs(dx) >= abs(dz) {return 1 if dx > 0 else 3}
	return 2 if dz > 0 else 0
}

// A click on cell (x, z): drive one cell toward it, or (aim) turn the turret toward it, the short way round.
click :: proc(g: ^Game, x, z: int, aim: bool) {
	if g.phase != .Play {
		press(g, .Start)
		return
	}
	d := toward(g, x, z)
	if d < 0 {return}
	g.new_armed = false
	if !aim {
		drive(g, d)
		return
	}
	switch (d - g.tank.turret + 4) % 4 {
	case 0:
		sound(g, .Bump)
		say(g, "The turret already points that way.")
	case 3:
		turn_turret(g, false)
	case:
		turn_turret(g, true) // a half turn takes two clicks, the first clockwise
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
	return "Arrows drive. Q and E turn the turret."
}
