# Tank on a Grid: design record

Working name, chosen by the agent.

## The user's decisions

- December 12, 2026: "in doing the poips update, the dead end piece looked to me like a tank. so we should
  start with 'move a tank on a grid' in the style of poips/pair the tiles, and see where that takes us."
  The tank's turret is Poips!' dead end: a block with one arm.
- December 12, 2026: it is turn based.
- December 12, 2026: "the direction of movement for the tank should be independent of how the turret is
  pointed." The turret points in the world; driving does not turn it.

## Provisional choices (the agent's, December 12, 2026; confirm with the user)

- An 8 by 6 board (Poips!' small size; at 12 by 9 the tank was too small to read). The tank starts in the
  middle, hull and turret north. No walls, enemies, firing or goal yet.
- A turn is one cell driven or one quarter turn of the turret. Driving swings the hull to face the way
  driven, in the same turn (no backing up). The board's edge stops the tank and costs no turn.
- Four directions for the turret, as the grid.
- Look: Poips!' camera (fixed, from the south, pitched 74 degrees), table and floor grid, dark green palette,
  m5x7 text, 320 by 200. Flat floor tiles; the hull cyan with an amber lamp on its front, treads green, the
  turret and gun magenta. Moves and turns animate.
- Controls: arrows or WASD drive, Q and E turn the turret anticlockwise and clockwise, N starts over (twice
  once driven). Left click (or tap) drives one cell toward a tile, right click turns the turret toward it
  (the short way; a half turn takes two). A strip of buttons for touch: Q, E, N. Gamepad: d-pad or stick
  drive, LB / RB (or X / B) turn the turret, Back or Start new.
- Effect sounds only; nothing is saved.
