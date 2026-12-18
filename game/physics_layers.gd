class_name PhysicsLayers
extends RefCounted
## Physics layer bits (Project Settings > Layer Names > 3D Physics), so code doesn't use bare
## numbers.

## Floors, walls, props, loose pieces: everything that collides.
const WORLD := 1
## Only the player collides with these (like a level editor's player clip): the smooth ramps over
## stairs, which the player walks up while props land on the real steps.
const PLAYER_CLIP := 2
## Anchored cable runs: nothing collides with them (the player, props and other cables pass
## through), but the torch and grab rays see them so they can be cut.
const CABLES := 4
## Things to take with E that nothing collides with (a finished fabricator item on its table):
## only the InteractTool's ray sees them.
const PICKUPS := 8
## The hit areas of WorldScreens, only for the ScreenPointer's ray.
const SCREENS := 128
