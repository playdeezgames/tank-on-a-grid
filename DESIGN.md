# Tank on a Grid: design record

Working name, chosen by the agent.

## The user's decisions

- December 12, 2026: "in doing the poips update, the dead end piece looked to me like a tank. so we should
  start with 'move a tank on a grid' in the style of poips/pair the tiles, and see where that takes us."
  The tank's turret is Poips!' dead end: a block with one arm.
- December 12, 2026: it is turn based.
- December 12, 2026: "the direction of movement for the tank should be independent of how the turret is
  pointed." The turret points in the world; driving does not turn it.
- December 12, 2026: "we want to turn the tank as well as the turret. and i want to have the concept of
  'movement points' per turn. a turn is 1 MP, move forward is 1MP, move backwards is 1 MP. turning the
  turret to any direction is 1 MP." A quarter turn of the hull in place, a cell forward or a cell back
  each cost 1 MP; pointing the turret any way (even a half turn) costs 1 MP.
- December 12, 2026: 3 MP a turn ("Keep 3").
- December 12, 2026: "unspent MPs do not carry over. there needs to be a way to discard unused MP." Ending
  the turn early discards them: Space or Enter, the strip's "Space" key, or A on a gamepad.
- December 12, 2026: "lets take this off of a board, and onto a larger map." A 32 by 32 map; the camera
  follows the tank.
- December 12, 2026: "there should be better on-screen indicators of what keys do what." Keycaps on
  screen for every control (see below).
- December 12, 2026: "needs trees. needs rivers. needs to shoot. shooting trees should destroy them" and
  "i should be able to toggle the key control overlay".

## Provisional choices (the agent's, December 12, 2026; confirm with the user)

- A 32 by 32 map, new each game (and with N): two rivers, one wandering north to south and one west to
  east, each with a bridge every 6 to 9 cells, and any pocket of land a bend cuts off joined by a bridge;
  then 7 to 10 woods (random-walk clumps) and scattered trees (4 in 100). The tank starts on the land
  nearest the middle, in a clearing (no trees in the 3 by 3 around it). The camera stands back as far as it
  did for the 8 by 6 board and glides after the tank; only the cells around the tank are drawn.
- Trees and water stop the tank (free, with a note); bridges carry it.
- Firing (F, 1 MP like every action): a shell flies the way the turret points, up to 8 cells, over grass,
  water and bridges, and knocks down the first tree it meets (the cell becomes grass). The map's edge stops
  it. The tree stands until the shell arrives, then a burst.
- The turn ends when the MP run out, or early (see above). A turn of
  the hull is a quarter. Already pointing the turret where asked, and the map's edge, cost nothing.
- Four directions for the turret, as the grid.
- Look: Poips!' camera angle (from the south, pitched 74 degrees), floor grid, dark green palette,
  m5x7 text, 320 by 200. Flat grass tiles; water sunk below them in blue with drifting ripples;
  bridges a brown deck with rails; trees a trunk and three tiers of green leaves; the hull cyan with an amber lamp on its front, treads green, the
  turret and gun magenta. Moves and turns animate.
- Controls: Up and Down (or W and S) drive forward and back, Left and Right (A and D) turn the hull, Q and E
  turn the turret a quarter, I J K L point it north, west, south, east, Space or Enter ends the turn, N
  starts over (twice once moved). Left click (or tap): a tile ahead drives forward, behind backs up, to a
  side turns the hull toward it; right click points the turret at it. Gamepad: d-pad or left stick drive
  and turn the hull, LB / RB turn the turret, the right stick points it, RT or X fires, A ends the turn, Y
  shows or hides the keys, Back or Start new. Middle click fires.
- On-screen keys: a HULL panel (top left, W over A S D, cyan) and a TURRET panel (top right, Q I E over
  J K L, magenta, and an amber "F fire"), each with lines on what the keys do; a bottom strip with Space
  "end turn", N "new map" and H "hide keys" / "show keys". H (or the strip's H) shows or hides the two
  panels, kept in `localStorage`. Every keycap can be clicked or tapped, lights up when its command is used (by any
  input), brightens under the pointer, and dims when it would do nothing (W or S at the map's edge). The
  I J K L key for the way the gun points is filled in. The HUD shows the turn, the MP left as pips, and the
  hull's and turret's ways.
- Effect sounds only. Only the key panels' shown or hidden is saved.
