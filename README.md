# Scrap incremental (working title)

First-person incremental game in an abandoned factory: cut voxel junk apart with a blowtorch,
melt the scrap in a crucible, salvage intact parts, buy upgrades, and work towards building
the Machine.

Godot 4.8, Forward+, Jolt Physics, GDScript.

Main scene: `levels/yard/yard.tscn`. WASD move, Shift run, Space jump, hold LMB to cut, hold RMB
to grab and drag (release to drop, release mid-swing to throw, mouse wheel for closer or
further), E to use things (switches, doors, the generator), Tab scanner, G throw a charge and X the next kind (once
you carry any), R next mode of the tool in hand (scanner modes, torch tips), Q or middle mouse turns the torch's strip, F3 debug
overlay, Esc menu (save, new game, quit). The
torch keeps working while you hold something. Upgrades and money are on the workshop terminal:
look at its screen and its cursor follows your view; LMB clicks (the torch stays off), the wheel
scrolls. The terminal runs on the generator (buried cable through a junction box); its own
mains switch is behind its cabinet doors. The parts bin and the crucible each have a console
beside them, built the same way: drop things in the bin and sell them from its screen (one at a
time or all at once; take something back out and it drops off the list); the crucible's screen
shows what it is melting and offers the crucible's own upgrade. The fabricator (a bench with a
print gantry beside the workshop terminal, its console to the right) builds things from slag:
pick a blueprint on its console to see its ghost on the plate, press Build, and it prints it
voxel by voxel, one slag each; take the finished item with E. The first blueprint is the wide
nozzle, a torch tip that peels a wide shallow strip (Q turns it vertical) and heats salvage
parts less, though it is too wide to cut them free. The second is the hauler drone: press E on
it on the plate and it lifts off and works on its own, carrying loose metal scrap within 25 m of
the crucible into it with a tractor beam (one drone at a time for now).

## Project layout

```
addons/vox_importer/   Imports MagicaVoxel .vox files as VoxelModelData (editor plugin).
addons/voxel_tools/    Editor tools: the Voxel Prop panel, and in Project > Tools: bake the weathering,
                       convert models to the project palette, write the palette image.
baked/                 Baked weathering of every preset (generated; commit it).
assets/audio/          Recordings. placeholder/ holds synthesised stand-ins, to be replaced.
assets/voxels/         Raw art: props/ (junk, loot) and structures/ (fence, pylon).
voxel/                 The voxel engine: destructible bodies, heat, weathering. Game-agnostic;
                       see voxel/README.md. voxel/native/ holds the native module's libraries.
native/                The voxel engine's native module (C++ GDExtension) source and build;
                       see native/README.md. godot-cpp is a git submodule: after cloning,
                       `git submodule update --init`.
game/                  Game rules that are not tied to one scene:
  economy/               Wallet, Slag and Upgrades autoloads, upgrade definitions, UpgradeId.
  fabrication/           Blueprint: what the fabricator can build.
  progression/           Unlocks autoload (things owned for good) and UnlockId.
  tools/                 TorchTip: how the torch cuts (round flame or a strip); ThrowableDef.
  restoration/           Restoration: wrecked machines rebuilt in place with slag.
  save/                  SaveGame autoload (when to save), WorldSave (a level as data and
                         back), SaveFile (the file), SaveContext (see Saving).
  settings/              GameSettings autoload: player settings in user://settings.cfg.
  features/              PropFeature: what a prop gets when it spawns (contents, a hinged
                         door, an attached scene such as a device).
  hazards/               Hazard (heat builds pressure, then it goes off) and its kinds:
                         ExplosiveHazard, CookOffHazard, GasTankHazard, AcidHazard (with
                         AcidPuddle), FusedCharge (grenade, napalm); Blast, BlastDef and
                         BurningSpill.
  interaction/           Interactable: anything usable with E.
  power/                 PowerGrid autoload, devices (source, switch, lamp), sockets, wires.
  scrap/                 What scrap is worth: Appraisal, ScrapMaterial, ScrapPart, ScrapPreset.
  sound/                 Sounds autoload (one-shots, volumes), SoundCue, MachineSound (start,
                         loop, stop), SignalSound, WorldSounds, ImpactSounds.
  spawning/              SpawnTable: weighted random choice of presets.
  gameplay.tscn          The per-level gameplay layer (HUD, overlay, slag, feedback).
  input_actions.gd       Input action names.
data/                  Content, as resources. No code.
  props/                 One ScrapPreset per kind of object (junk, containers, loot).
  materials/  parts/     ScrapMaterial and ScrapPart definitions.
  spawn_tables/          What the junk field drops, what lockers and safes hold.
  throwables/            ThrowableDef per charge the player can carry and throw.
  blasts/                BlastDef per kind of bang (fuel can, ammo pop, gas cylinder).
  weathering/            Weathering styles.
  sounds/                SoundCue per sound: which recording, how loud, how far it carries.
  upgrades.tres          The upgrade catalog (order on the terminals).
player/                Player scene and controller; tools/ holds the torch, grab, interact
                       tool, screen pointer and scanner/ (the scanner and its modes).
world/                 Things in the world, one folder each: crucible/, parts_bin/,
                       junk_field/, slag/, power/ (device scenes), hazards/ (hazard scenes,
                       effects/ explosion and gas jet), environment/ (sky, light, floor shader),
                       terminals/ (terminal device scenes: screen, mains switch, socket).
ui/                    hud/, world_screen/ (screens in the world), terminal/ (what terminals
                       show: upgrade panel, money), debug/, feedback/ (floating world text),
                       theme/.
levels/                Playable levels, one folder each.
tests/                 Headless test suite (see Testing).
tools/                 Scripts outside Godot (ignored by the editor).
```

Scripts sit next to the scene that uses them. Files and folders are `snake_case`, classes
`PascalCase` (the Godot style guide).

## How it fits together

- **Layers.** `voxel/` knows nothing about the game. The game extends its resources:
  `ScrapPreset extends VoxelBodyPreset` (adds features),
  `ScrapMaterial extends VoxelMaterial` (adds a slag yield), `ScrapPart extends VoxelPart`
  (adds a price and the damage rule). Bodies keep a reference to their preset, shared by every
  piece cut from them, so game code can always find out what a piece came from.
- **Prices** are worked out in one place, `game/scrap/appraisal.gd`: slag by material,
  part conditions, the "cut free" rule, what the parts bin pays, labels. Metal gives slag, parts
  and finds give money; melting pays none. Everything that pays calls
  `Wallet.earn(base_price)`, which applies the Parts dealer upgrade; to show a price, use
  `Wallet.sale_price(base_price)`.
- **Slag** (autoload `Slag`) is the build material: a fraction per metal voxel
  melted (`ScrapMaterial.slag_yield`, 0.02 for steel to 0.05 for copper, given for a 2 cm voxel
  and scaled by volume; plastic, glass, rubber, wood and the like give none). The crucible gives
  all of it, the torch's beads half (`SlagBeads.recovery`, raised by Slag recovery). Prices are
  whole units (`Slag.format`), the stock is a float (`Slag.format_amount`).
  `Slag.add(units)`, `spend(units)`, `collected`/`changed` signals. The HUD's `SlagCounter`
  runs up to it (any amount in about half a second), stays for the HUD counter
  time and fades.
- **Fabricator** (`world/fabricator/`, attached to `data/props/fabricator.tres`): a
  PowerDevice on the machine's body (the yard feeds its console from the crucible console, and
  it chains off its console). It starts as a wreck (see Restoration) and powers up by itself
  when the last section is in; until then `is_operational()` is false. `Blueprint`s (`data/blueprints/`) are a voxel source + voxel size + what
  taking the result grants (`grants`, an UnlockId; `once` = never twice). Cost = voxels, one
  slag each, spent as each voxel goes down (`Slag.spend(1)`): no slag or no power pauses it.
  `seconds_per_voxel` (0.2, exported on fabricator.tscn) sets the speed, so time grows with
  size. States IDLE / PREVIEW (ghost) / BUILDING / DONE; `select(blueprint)`, `start()`,
  `cancel()` (refunds what was spent), `take(by)`. Visuals are two MultiMeshes in build order
  (bottom layer up, rows back and forth): the ghost (`fabricator_ghost.gdshader`, hides
  instances below `built_count`) and the built voxels (`fabricated_voxel.gdshader`, instance
  colour = palette colour, custom data = build time: white-hot, cooling to the colour). The
  gantry is painted in the machine's model as three parts (bridge, head, tool) that move as
  `VoxelMovingPart`s: lifted out of the body and drawn as meshes, same colours and wear. The finished item has no physics: only a
  box on `PhysicsLayers.PICKUPS` (layer 4, nothing collides with it; the InteractTool's mask
  includes it) with an Interactable "Take ...". `FabricatorTerminal` is its console screen.
- **Restoration** (`game/restoration/`): a prop with a `RestorationFeature` (first in its
  features) starts out wrecked. Each `RestorationSection` is a set of boxes in voxels, a slag
  price, a time and how ragged a stump it leaves. Sections are rebuilt in order, started with E
  on the wreck or from a console: voxels return to the real body (`VoxelBody.restore_cells`),
  white-hot, paid as they go; it waits for slag, and for whoever stands in the way. Saved as
  what it is, a body with voxels missing. Tests get the finished machine with
  `get_fabricator()`; `finish_now()` / `Fabricator.restore_now()` skip the work.
- **Blueprint tickets** (`Tickets` autoload): a `Blueprint` with `starts_known` off is offered
  only once its ticket was fed into the `BlueprintSlot` on the console, which uses it up. A
  ticket is a prop with a `TicketFeature` (`data/props/tickets/`); E pockets it, it can't burn,
  and one that lands in the crucible or falls out of the world goes to the pocket by itself. A
  `Stash` node in the level hides one thing in a container the level places, once per game.
  To add one: a Blueprint (unique `id`, listed on fabricator.tscn), a ticket preset, a Stash.
- **Boosts** (`UpgradeCatalog.boosts` in `data/upgrades.tres`): what the player owns
  (`UnlockId`) multiplies an upgrade's value on top of the levels bought. A blueprint grants the
  id. The scanner and its modes are unlocks too (`ScannerMode.unlock`).
- **Blueprints that deploy**: `deploys` (a scene put where the finished item stood, then
  `activate(blueprint)`), `active_group` + `max_active` (0 = no limit; the fabricator won't
  start another while that many exist: `get_active_count()`, `get_unavailable_reason()`
  "1 / 1 active"; raise it with an upgrade later), `take_verb` ("Activate").
- **Hauler drone** (`world/drone/hauler_drone.gd/.tscn`, class HaulerDrone, group `drones`;
  `data/blueprints/hauler_drone.tres`, model `hauler_drone.vox`, 2 cm, 284 voxels). No physics
  of its own: it steers its position (`velocity`, acceleration-limited), cruising
  `cruise_height` (1.8 m) above the highest thing under its footprint (centre and four corners,
  the carried piece's width if wider) here, a little ahead and towards its goal; too low, it
  climbs before moving on. States LIFTING_OFF, IDLE (drifts around a spot 2.2 m from the
  crucible, towards where it was made; scans every 0.5 s), APPROACH (over the piece, then down
  to `beam_height` above it), LOCKING, CARRYING, DROPPING (over the crucible, piece bottom
  `drop_height` above the rim), back to IDLE. `is_haulable(body)`: loose (not frozen,
  anchored, indestructible, held), resting, at most `max_lift_kg` (40), fits the crucible
  end-first (two smaller sides <= `max_fit` 0.7 m, longest <= `max_length`), not hot or
  fracturing, not seated or a container, no live Hazard, no Collectible, not a freed part
  (`Appraisal.is_salvaged`), has metal (melt value), not in the crucible or a parts bin; the
  nearest within `search_radius` of the crucible wins. Claims are shared (static), so drones
  never chase one piece; give-ups are blacklisted 20 s. Carrying: the piece stays a rigid body
  with layer and mask 0 and no gravity, steered by velocity to hang under the emitter with
  its longest side upright (no collisions, so no contacts to pay for); released with its
  layers, gravity and the drone's velocity. It lets go if the piece is grabbed or cut away, and
  when the drone leaves the tree. Visuals: the blueprint's cubes (same shader as the plate, so
  no pop), blades (palette index 8) as four rotors spinning in pairs; yaw towards travel, tilt
  into acceleration, a hover bob, an additive beam cone and a light at the piece.
- **Unlocks** (autoload): `has(id)`, `grant(id)`, `revoke(id)`, `reset()`, signal `granted`. Ids
  in `UnlockId`. The HUD announces a new torch tip.
- **Torch tips** (`TorchTip`, `data/torch_tips/`, the torch's `tips` list): R switches to the
  next one the player owns (`unlock`). A strip tip (`strip_width` > 0) fires `strip_rays`
  parallel voxel rays along the strip axis; each heats a shallow spot where it lands
  (`depth_voxels`, `heat_radius_voxels`, `heat_multiplier` x the torch's rate), so the strip
  follows curved surfaces; melted voxels are reported once per body per tick, and a line is
  drawn where the beams land. `rotatable`: the rotate action (Q, middle mouse) turns the strip
  between horizontal and vertical over `STRIP_TURN_TIME` 0.12 s (`turn_strip()`,
  `is_strip_vertical()`, `get_strip_axis()`). `part_heat`: heat on salvage parts
  (`Appraisal.salvage_slots`) relative to the rest, through the engine's
  `VoxelBody.apply_heat(..., part_heat)`, a multiplier per part slot
  (`VoxelBody.part_heat_scale(slots, scale)`; native `heat_capsule` takes parts + part_scale,
  API 3). The wide nozzle: 16 cm, 9 beams, half a voxel deep, heat 0.5, parts 0.3: a layer a
  second on a fixed spot; on an exposed compressor 2.5 s costs it 1.1% (standard flame 2.0%).
  Part heat has a sharp threshold: at 0.2 or less cooling wins and parts never melt.
- **Settings** go through `GameSettings.get_value(key)`/`set_value(key, value)`, with defaults
  and limits in the script and a `changed` signal. There is no settings screen yet. The only
  setting is `hud_counter_seconds`, an accessibility setting: how long HUD counters stay
  readable (default 2.5 s).
- **The parts bin** keeps loose things dropped in (it polls its zone each physics frame, so a
  body whose collision is rebuilt while cut in the bin isn't lost) and sells them on request:
  `sell(body)`, `sell_all()`, `contents_changed`. The crucible keeps running totals for its
  screen (`total_melted_kg`, `total_slag`, `get_melt_rate()`,
  `get_piece_count()`).
- **Upgrades** are data (`data/upgrades.tres`). Code reads an effect with
  `Upgrades.get_value(UpgradeId.SOMETHING, base)` and listens to `Upgrades.changed`.
  Bought levels are small steps (each upgrade about doubles in all); the big jumps are boosts
  from blueprints. economy_test keeps every upgrade within x3.
- **Signals between systems.** The torch only cuts and emits `melted(body, cells, point, normal)`;
  `SlagBeads` turns that into slag. Bodies emit `piece_detached`; the feedback layer shows the
  part's price or the slag in the piece. Systems in the gameplay layer find the player through `Player.GROUP`.
- **Spawning.** `VoxelBodyPreset.spawn(parent, placement)` creates and places a body; a
  `ScrapPreset` then applies its `features` in order. `VoxelSpawner` (a scene marker),
  `JunkField` and contents tables all go through it.
- **Features** make props more than scrap, as data on the preset: `ContentsFeature` (things
  inside or on shelves, each its own body, seated in the container's slots: see Containers),
  `CollectibleFeature` (pocket it with E for its part value, e.g. a wad of cash),
  `HingedDoorFeature` (a door part becomes its own body on a hinge joint when opened, merged into the prop while shut on a loose prop, opened with
  E), `SlidingPanelFeature` (E slides a panel part a few voxels along the prop, then it falls
  off: the PC's side panel), `PullOutFeature` (parts seated in sockets that E slides out whole,
  each present only by chance: RAM sticks), `AttachSceneFeature` (any scene attached to the body, e.g. a device's logic, lights and
  sockets). A new kind of behaviour is a new `PropFeature` subclass.
- **Physics layers** are named in Project Settings and in `PhysicsLayers` (`WORLD` 1,
  `PLAYER_CLIP` 2, `CABLES` 3, `SCREENS` 8); use the constants, not numbers.
- **Containers.** A prop with a `ContentsFeature` gets a `ContainerContents` node. What is
  inside sits in slots, seated: frozen (kinematic), carried along, colliding with everything
  but the container and its doors. Loose small things pressed against a heavy container's walls
  kept it jittering and creeping (a 195 kg vending machine of 0.1 kg cans is a 2000:1 mass
  ratio the solver can't settle), so nothing inside is left loose.
  - Slots are space, not counts: each surface (`levels`, or the inside floor) is a
    `ContainerSurface`, a map of the room above each column of the container's voxels and
    whether it is held up. A thing fits where every column under its footprint has the room,
    40% of it and every 2-voxel edge band are held up (nothing hangs over a shelf's front, a
    wire rack's gaps still hold), with a voxel of air to its neighbours. Lookups are O(1)
    with summed-area tables. Surfaces are shared by unchanged copies of a container and
    patched over the columns a change touched (`VoxelBody.shape_changed`).
  - `layout`: `ROWS` from the back (shelves, fridge, oven, locker), `LANES` from the front
    along `lanes` (vending machine), `SCATTERED` at random spots and angles (chest, safe).
  - A loose thing that comes to rest on a surface of an upright container (within 30
    degrees) glides into the nearest free slot (0.15 s), turned onto the face it lies on and
    square to the container (put-away things pack tidily; only spawned loot lies scattered).
    One that fits nowhere but lies still inside (or piled over the rim) is held where it rests.
  - E (`TakeOutHandle`; cash keeps its "Take $") slides a thing out along the `openings`
    direction facing the player, whatever is in its way first (the front can of a lane), then
    tosses it to them, like a RAM stick. It passes through the player until clear.
  - Things come loose when grabbed, edited (any `VoxelBody.editing`: torch, blast), when
    voxels near them are cut away or break off with a piece (a shelf cut loose takes its
    load), and when the container goes. While it is open (a door open or gone, or `enclosed`
    off: open shelves) a container tipped past 35 degrees spills its slots, and things held
    where they rested go when it turns 25 degrees from how it lay. A shut container keeps
    everything however it moves, and spills when opened upside down. What just let go stays
    loose for 1 s.
  - Records: a still container more than 14 m from the player keeps the untouched things in its
    slots as records (preset, variant, slot), not bodies; within 10 m it makes them again where
    they were, 6 per physics frame. A cut or a piece breaking off, or being tipped open, makes
    them all at once first. Containers spawned far away start as records and make no bodies
    (the footprint comes from `VoxelBodyPreset.get_variant_extent`). Damaged or hot things and
    things resting outside slots stay bodies. Asleep containers skip their looks for loose
    things. `ContainerContents.records_enabled` turns it off; the test runner does, per test.
  On a loose prop a shut door is merged into the prop's body (no joint):
  E splits it off and opens it, and once shut and still it goes back (`VoxelBody.absorb`).
  Fixed props (the terminal, consoles, the fence) keep the joint.
- **Player controller:** `floor_block_on_wall` is off on the player: on, it now and then stopped
  the player dead walking up a stair ramp (about half the climbs of a 3 m flight). Crouch
  (hold Ctrl or C) shortens the capsule from 1.8 to 1.0 m (from the top, feet stay put), eyes
  to 0.95 m, speed 1.6 m/s, no running or jumping. Letting go stands up only when a shape query
  of the standing capsule (3 cm slimmer, so walls leaned on don't count) finds nothing: a ray
  up would miss something over the edge of the player. Ladders stand the player up first, or
  can't be mounted. F toggles a head torch (`Flashlight`, a SpotLight3D on the camera, offset
  right and down so its shadows show). `physics/common/max_physics_steps_per_frame` is 4 (default
  8): below 15 FPS the game slows down instead of piling up physics steps, which made a heavy
  tick spiral into single-digit FPS on slower PCs.
- **Simple collision for moving bodies.** A moving body collides as ONE simple shape (a box when
  its voxels fill 80% of their bounds or reach all eight corners, else the convex hull of its
  collision boxes' corners; a sheet keeps its 4 cm slab) instead of its exact boxes. In a pile,
  contacts grow with the square of the box count: a 100-object drop has 100 shapes instead of
  8,536 (benchmark below). Exact collision only where physics needs it, kept for a moment after
  (`VoxelBody.request_detailed_collision`, `DETAIL_HOLD` 1 s): what is held (`hand_driven`), an
  open container (its inside matters), a container letting something go (the item is inside its simple shape), a body shedding a
  piece and a new piece (1.5 s; a piece fits exactly where it came from). Going back to simple
  only when the simple shape fits where the body is (`simple_fits`: nothing overlapped by more
  than 1 cm), else it stays exact and tries again. The simple shape is rebuilt at most twice a
  second while voxels keep going (each shape change resets contacts; a body burning on the
  floor crept). `collision_detail = DETAILED` on a preset keeps a body exact; frozen/anchored
  bodies keep their exact trimesh. Known trade-off: a hull fills concave space, so a stove on
  feet over a bump rests on its hull's bottom (tilted) instead of straddling it. Switching to
  exact is one compound rebuild, not one per box, for a resting body (it steps out of the
  physics space while its boxes go on): a fridge's 190 boxes went from 3.5 ms to 0.9 ms. It
  stays asleep if it was.
- **Native module.** The voxel engine's hot paths run in C++ (GDExtension, `native/`):
  chunk meshing, collision boxes, paving, the split search, heat (flame, sphere, bath, heat
  moving into cut-off pieces), piece copies, cell counting, the voxel ray walk
  (`VoxelRaycast.trace_grid`; API 4). `VoxelNativeBridge` picks it when
  it is loaded; every function keeps its GDScript version as the reference and the fallback
  (macOS has no library yet; `VOXEL_NATIVE=0` runs GDScript). `native_test` checks the two
  agree. Libraries for Linux and Windows x86_64 are committed in `voxel/native/bin/`.
- **Melt stress test** (`tests/benchmarks/melt_stress.tscn`): a dozen big things dropped in
  stacks, then melted one by one with a boosted torch (heat 120/s, 7-voxel radius, 0.3 m deep,
  10 m reach). 60 s, this sandbox (the developer's PC ~2.5-4x slower):
  | | before | GDScript now | native |
  |---|---|---|---|
  | frame avg / p95 / worst | 9.7 / 21.1 / 172 ms | 5.9 / 14.8 / 99 ms | 3.9 / 7.5 / 21 ms |
  | frames over 16.7 ms | 358 of 3600 | 132 | 2 |
  | spawn of the 12 | 257 ms | 286 ms | 93 ms |
  Besides C++: shape changes on moving bodies are batched (out of the physics space and back,
  motion restored: a moving vending machine's 300 box changes cost 150 ms one by one), heat
  moving into a cut-off piece reads only the chunks the piece overlaps (was every hot chunk,
  up to 50 ms in GDScript), and the torch's sphere sweep stops at the ray's hit (sweeping a
  10 m flame through a pile was 1 ms a frame). `VoxelProfile` times sections of voxel work.
- **Strip stress test** (`tests/benchmarks/strip_stress.tscn`): the fully upgraded wide nozzle
  swept over a fully stocked vending machine for 10 s (glass, lanes, 30 cans woken and cut);
  `CATCHUP=4` runs 4 physics steps per frame, as a slow PC does when it catches up. Native,
  per frame with 4 steps: average 11.25 -> 4.87 ms, p95 20.5 -> 7.7, worst 27.4 -> 11.1,
  frames over 16.7 ms 119 -> 0 of 600. From: (1) the strip's beams on one body are one group
  of edits (`VoxelBody.begin_edits()` / `end_edits()`: bookkeeping and signals per removal,
  rebuild, split and mass once); (2) the torch heats once per rendered frame, physics steps in
  between add their time to the next heating (`MAX_HEAT_STEP` 0.1 s); (3) `VoxelBudget` is per
  rendered frame, so catch-up steps share 4 ms instead of each taking 4; (4) a moving body on
  its simple shape isn't taken out of the physics space for box rebuilds (they don't touch
  it); (5) containers don't seat loose things until they haven't been cut for 1 s
  (`SEAT_AFTER_EDIT`; the shelves were re-measured mid-cut, 12 ms once); (6) slag beads move
  in `_process` (drawn only); (7) the ray walk in C++.
- **Nothing flung by a cut** (`cut_blocks_test`, melt stress test): with collision blocks
  (`collision_cell` > 1) a piece's grid is aligned to its source's block grid and a block cut
  through belongs to the side with more of its voxels (both solid, they started overlapping:
  pieces flew at up to 60 m/s, a sawn post stuck in its stump). A piece inherits at most
  10 rad/s of its source's spin (`PIECE_MAX_SPIN`) and bodies under 200 voxels spin at most
  20 rad/s (crumbs under the torch whirled to Jolt's 47 rad/s cap; pieces cut off them were
  thrown at 15 m/s). A container lets go of seated items that touch an outside body while it
  moves (`ContainerContents._release_pressing`): kinematic, they pushed what they touched,
  which pushed the container, which carried them further in (a chest on a melting vending
  machine reached 23 m/s). Left as designed: a fuel can set off by the torch throws small
  pieces at up to 14 m/s (its blast's `max_speed_change`).
- **Tools trace voxels, not collision.** Torch, grab and interact rays use
  `VoxelRaycast.cast`: a physics ray, and where it hits a voxel body, a walk through the body's
  grid (Amanatides-Woo) to the first solid voxel; a ray that meets only a body's shape (an open
  drum's hull, a hole you cut, paving) goes on, and anything inside the shape in front of the
  voxels is still found. So aiming and cutting never switch a body to its exact boxes. Awake on
  exact boxes, bodies crept: a drum being cut walked 11-58 cm in 10 s, one on its side rocked
  in 80-90% of frames even uncut; on its simple shape it stays still (`cut_stability_test`).
  The torch's sphere sweep (for edges the ray just misses) checks `has_solid_near` before
  using a contact on a voxel body.
- **Falling sections stay put** (`shelf_fall_test`): a shelving's top section cut free flipped
  or slammed down 1-1.5 s later in about half the tries. Two causes: a container re-seated an
  item lying on the falling section onto the shelf below, and seating is kinematic, so the item
  glided down through the section (`ContainerContents._rests_on_us`: only what rests on the
  container, its seated things or a loose pile is seated); and the section went to its simple
  box over seated cans because the fit check read only 32 contacts, all used up by the post
  stumps it rested on (`VoxelBodyCollision.FIT_MAX_RESULTS` 512).
- **Player pushing.** The player pushes only what they try to move into (intended velocity
  before `move_and_slide`, `PUSH_INTENT_SPEED` 0.1 m/s): standing against or overlapping
  something reports a slide collision every frame, which pushed it along at 0.5 m/s.
- **Jolt penetration slop: keep the default (0.02).** At 0.002 an awake drum on exact boxes
  crept ~33 cm in 10 s; at 0.001 an open chest's lid swung through its hinge limit. Thin
  sheets collide as 4 cm slabs instead (see below).
- **Collision paving.** `collision_pave` (preset and body) collides with holes up to 2 voxels
  across filled (`VoxelPaver`): an empty cell is paved when, along two axes, it sits in an
  empty run of at most 2 with solid at both ends. Grating, perforations and notches close;
  slots, outlines, inner corners and anything cut wider stay open. On for shelving, catwalk
  tiles and stairs: shelving collision 5,680 triangles to 1,008 (472 boxes to 48 when it
  moves), catwalk tiles about 3,600 to 400-770, stairs 6,800 to 2,700-3,100. Small things rest
  on the grating instead of dropping through. The paved grid sits beside the voxels; an edit
  re-paves only the cells within 2 of it (0.15 ms) and rebuilds the collision of chunks whose
  paving changed, also across a chunk edge. Copies share the template's paving until edited,
  and every weathered variant shares one paving (weathering only recolours). Paving a preset
  costs 11-33 ms once per session (GDScript; a GDExtension candidate); yard load time is
  unchanged, as frozen copies now also reuse the template's collision faces. A template's
  collision caches are kept per collision setting (`VoxelSpawnTemplate.collision_key`), so a
  copy set differently from its preset builds its own.
  Benchmark: `godot --headless --fixed-fps 60 --path . res://tests/benchmarks/pile_drop.tscn`
  (env `BENCH_MODE=detailed` for the old way, `BENCH_COUNT`, `BENCH_RENDER`).
- **Thin pieces and Jolt settings.** Jolt lets bodies sink up to its penetration slop (2 cm,
  the default; Project Settings > Physics > Jolt Physics 3D) before pushing them apart, more than
  a 1 cm sheet is thick: thin pieces sank into what they landed on and stuck. So moving sheets
  (thinner than `VoxelBody.min_collision_thickness`, 4 cm, along one axis and at least 10 cm
  across the other two) collide as a slab that thick (they rest up to 1.5 cm above a surface);
  chips and rods keep exact collision, so small chips still drop through grating. Don't lower the slop instead: 5 mm fixed the
  sinking but made everything that came to rest jitter for seconds. An overlay panel that comes
  off a frame (the PC side panel) should move a couple of voxels out as it slides, clear of the
  frame. `position_steps` is 4 (default 2). The player pushes loose bodies they walk into up to
  their own speed, at most `Player.PUSH_FORCE`.
- **Interaction.** An `Interactable` anywhere under a physics body registers on that body; the
  player's `InteractTool` uses the one nearest the crosshair hit. Connect to `interacted`. Give a
  small control on a big body a `reach` (meters), so it is only offered when the crosshair hits
  near it (the terminal's mains switch).
- **Hazards.** A hazard scene attached to a prop watches the heat of its dangerous part (cheap:
  the hottest voxel per chunk, kept by the heat field). Above `trigger_heat`, pressure builds;
  past `warning_pressure` it vents and shudders; at 1 it goes off. Cutting into the part is a
  breach: a fuel can blows, ammo cooks off, a cold gas cylinder becomes a rocket (a pressurised
  one blows). Every bang is a `Blast` (data: `BlastDef`): a crater in nearby voxel bodies, heat
  that makes things glow, melt and other hazards build pressure (chain reactions), a push on
  bodies (and on pieces that break off afterwards), knockback and screen shake for the player,
  and the fireball effect. It can also throw `fragments` (each a hole in what it hits first) and
  break what is brittle (`VoxelMaterial.brittle`: concrete, glass, wood, ceramic) into chunks
  within `shatter_radius`; metal is only holed. Everything flies on the frame of the bang; the
  damage is worked out over the next frames, nearest first, within a budget all blasts share.
- **Charges.** A grenade or napalm charge is a small prop with a `FusedCharge` (a hazard with a
  fuse, or that bursts on impact) and a `ThrowableDef`; `ThrowTool` carries them by number, a
  `SupplyCrate` hands them out. Napalm leaves a `BurningSpill`: blobs that stick, burn, creep on
  and drop. Its melting is queued (`apply_heat_sphere(..., immediate = false)`), so many small
  fires cost little.
- **Power.** `PowerGrid` (autoload) links `PowerSocket`s: inside devices that conduct (a closed
  switch, a lamp you can chain), and through `Wire`s whose two ends sit on sockets. Sources feed
  the network; everything reached gets `set_powered(true)`. A device only works while its body
  holds its `required_part` (a lamp needs its bulb). Wires are thin voxel bodies pinned at both
  ends: cut one with the torch and the power stops there.
- **Sound.** One-shots are `SoundCue` resources played with `Sounds.play_at(cue, position)` (or
  `play(cue)`, no position) from a pool; a cue says how many may sound at once and how soon
  again. Things that go on are `MachineSound` nodes: set `running` and the start, the loop and
  the stop fade into each other (equal power), the loop into itself at its end, whichever way it
  is switched in between; `set_running(value, false)` skips the start (a level that loads).
  Gameplay scripts don't play sounds: a small node next to them follows their state and signals
  (`FabricatorSounds`, `TorchSounds`, `CrucibleSounds`), `SignalSound` plays a cue on any signal,
  and `WorldSounds` in `gameplay.tscn` covers payoffs, doors and falling scrap. `ImpactSounds`
  hears a hit as a sudden change of speed, for a few bodies at a time, so no body needs contact
  reports. Buses: Master (with a limiter) > Effects > World, Machines, Tools; Master > Interface.
- **UI** is built in scenes and styled by the project theme (`ui/theme/game_theme.tres`, set in
  Project Settings > GUI > Theme). Labels pick a style with a theme type variation (`HudHint`,
  `TerminalTitle`, ...), so colours and sizes are changed in one place.
- **Screens in the world** (Doom 3 style) replace menus: a `WorldScreen` renders a Control scene
  into a SubViewport drawn on a flat quad, with a thin hit area on physics layer 8 ("screens").
  The player's `ScreenPointer` ray finds the screen under the view (walls and held things block
  it), puts the screen's own cursor where the view points, and turns the torch button and wheel
  into mouse events pushed into the viewport; a press that starts on a screen stays with it until
  released. While pointing, the torch stays off and mouse look slows to
  `ScreenPointer.look_sensitivity` (inspector, on the player's ScreenPointer). The world keeps
  running; nothing pauses. The HUD only keeps the crosshair, hints and "+$" gains.
- **The scanner** (Tab) is one tool with modes (R): each mode is a `ScannerMode` child of
  `player/tools/scanner/scanner_tool.tscn` that builds its overlay in `_on_enter()` and removes
  it in `_on_exit()`; the torch is put away while it is out. **Wires** draws every cable, buried
  ones too, through walls and floors (`scan_line.gdshader`): blue with pulses running the way
  power flows (`PowerGrid.get_wire_flow()`, worked out breadth-first from the sources), grey
  and still when dead; device sockets light up when powered. **Components** boxes the
  ScrapParts inside things within 8 m (`VoxelBody.get_part_bounds()`), green to red with
  damage, grey when worthless, and labels those on the thing under the crosshair or close by
  with condition and price; finds inside closed lockers and chests show too.
- **Fixtures** the game can't do without (the workshop terminal and its doors, the starting
  generator, the junction box and armoured cable feeding the terminal) are `indestructible`
  presets: the torch doesn't light on them, blasts don't carve them and they can't be grabbed.
  The generator and the terminal can still be switched off. A screen with no power (or switched
  off) is dark glass and can't be pointed at.

## Adding things

**A fabricator blueprint.** Model the item in MagicaVoxel (1 cm voxels suit small things), put
the `.vox` in `assets/voxels/props/`, make a `Blueprint` in `data/blueprints/` (source,
voxel_size, display_name, description, `grants` with a new `UnlockId` constant) and add it to
the `blueprints` list on `world/fabricator/fabricator.tscn`. Its cost is its voxel count. To make
the unlock do something, check `Unlocks.has(UnlockId.X)` where it matters (a TorchTip's
`unlock`, for instance).

**Something the fabricator deploys** (a drone, a machine): give its blueprint `deploys` (the
scene) and, to cap how many exist, `active_group` + `max_active`. The scene gets
`activate(blueprint)` where the item stood; the blueprint's voxels can draw it (see
HaulerDrone._make_visuals). A scene can't refer back to its own blueprint (cyclic load).

**Ground.** A `VoxelTerrain` draws a picture: one pixel per column, red = kind of ground (numbered
as in its `VoxelTerrainPalette`, `data/terrain/yard_ground.tres`), green = tone (128 plain), blue =
height in steps. The yard has three: `ground.png` (8 cm columns, 2 cm steps, no collision of its own:
the flat `Floor` carries everything) `field.png` (the same, for the junk field) and `hills.png` (40 cm columns, 20 cm steps, with collision).
`python3 tools/terrain/make_yard.py` and `make_field.py` draw them, and place the weeds and pines (`VoxelScatter`);
the layout is a list of roads, slabs and puddles near the top of each part. The pictures can also be
painted by hand (keep the red values whole). Change a colour or its grain in the palette.

**A building or backdrop** is a scene in `world/structures/`: a `VoxelModelInstance` and a few box
shapes. Models are in `assets/voxels/structures/`, with bigger voxels than props (4 to 22 cm, on
the preset). They can't be cut.

**A scrap heap.** A `ScrapHeap` (world/scrap_heap) is made of real props, asleep where they once
settled (its `ScrapHeapLayout`), over a `scrap_mound.tscn` that can't be cut. Its `SpawnTable`
(`data/spawn_tables/scrap_heap.tres`) says what is in it. After changing the table, the mound, the
bay or what stands near it, settle it anew (under a minute; `-- heaps=Heap1,FieldHill` for only some):
`godot --headless --fixed-fps 60 --path . res://world/scrap_heap/settle_heaps.tscn`. A wide, flat drop
box with `tumble` off makes a field of litter (FieldLitter). Keep loose props out of a
heap's way: what leans on them comes down when they are pushed.

**A machine that is never cut, moved or saved** (the crucible, the parts bin): model it like any
prop and draw it with a `VoxelModelInstance` in its scene (scale = voxel size, position = where the
model's corner goes), with a few simple collision shapes. The crucible's cavity (0.8 x 0.8 m) and
the bin's inside (1.04 x 1.04 m, floor 8 cm up) must stay where they are in the models.

**A torch tip.** A `TorchTip` resource in `data/torch_tips/` added to the torch's `tips` on
`player/tools/torch_tool.tscn`; `unlock` empty means always available. A round tip scales the torch's own flame (`flame_width`,
`flame_depth`), a strip tip has its own shape.

**A new piece of junk.** Model it in MagicaVoxel with the project palette
(`tools/palette/PALETTE.md`: slots are materials), drop the `.vox` into
`assets/voxels/props/`, then make a `ScrapPreset` in `data/props/`: a `VoxelModelSource` with the
model, a weathering style, density, heat resistance and value per kg. Add it to
`data/spawn_tables/yard_junk.tres` with a weight, or place a `VoxelSpawner` with it in a level.
Its weathering is baked the first time you run the game from the editor (or with Project >
Tools > Bake Voxel Weathering); commit the new file in `baked/` with it.

**Materials and salvageable parts.** Materials come from the palette: each slot means one
material in every model (`data/palette/scrap_palette.tres`, a `VoxelPalette`; the project setting
`voxel/palette/project_palette` names it). A preset only lists exceptions (`materials` on its
source). A part (`ScrapPart`, a door, a lid) needs slots nothing else in the model uses, mapped
in `parts`; to look like the body around it, it uses their twins (slot + 128). The Voxel Prop
panel does this for a region you pick. New materials and parts are resources in
`data/materials/` and `data/parts/`. A part sells once cut free (part voxels at least half the piece) for
`value * integrity²`, and for nothing below `min_integrity`.

**Doors, screens, devices: the Voxel Prop panel.** Select a preset and the panel (bottom of the
editor) shows it: worn, as painted, by material or by part. Click a voxel to see its slot,
material and part. "Place on the model" lists what the preset's features put on it (hinges,
attached scenes): click where it goes, or type it. For a door, the slider swings it and the line
below says whether it cuts into the frame. A feature shows up there by overriding
`PropFeature.get_placements()`. Spawners show the real model in the 3D editor.

**Lights.** Paint them in the palette's light slots (97-104). `PowerDevice.is_lit()` switches the
lights of its body (`VoxelBody.set_lit`); without a device they are always on.

**Things to find.** Make a `SpawnTable` in `data/spawn_tables/` and add a `ContentsFeature`
with it to the container preset's `features`. It rolls `rolls` times per surface
(`empty_chance` for nothing each time) and seats each item in a free slot as `layout` sets
things out (see Containers). Surfaces are the inside floor (found from the centre column), or
`levels`: heights in voxels, the first empty layer above each shelf (see
`data/props/shelving.tres`). Set `openings` to the model directions things come out along (+Z
front by default, +Y for a chest, both ways for open shelving) and, for `LANES`, `lanes` to
each lane's centre column. A found item is a `ScrapPreset` whose colours all map to one
`ScrapPart`; add a `CollectibleFeature` if it should be pocketed with E instead of sold from
the parts bin. Set `enclosed` off for open shelving, so it spills when tipped over.

**Small scrap.** `data/props/scrap/` holds simple, recognizable junk for lying around in
numbers (rod, flat bar, angle, channel, coil spring, pipe flange, bent, folded and corrugated
sheet, pipe elbow), all in `data/spawn_tables/small_scrap.tres`. Models `scrap_*`: 2 cm voxels, bare steel or old paint, rusted by
`rusty_metal`; solid where a hollow would only add collision boxes (the spring's gaps and the
elbow's bore are a dark colour kept out of weathering with `protected_indices`). At most 33
collision boxes each. As ordinary bodies, 1000 of them cost (this machine, headless):
spawning ~180-200 ms, a physics tick of ~3.6 ms at rest (1.6 ms without), ~45-65 ms while
1000 fall at once, and ~2100 more render objects. So thousands want drawing without bodies
(one MultiMesh per shape) and a body only near the player or where something happens, like
container records.

 Give the door its own colours in the model, map them to a `VoxelPart` (e.g.
`data/parts/locker_door.tres`) and add a `HingedDoorFeature`: the part, a point on the hinge
line in voxels, and the axis (right-hand rule: left edge of a front door opens around DOWN;
a lid hinged on the back top edge opens around LEFT, see `data/props/chest.tres`). Open lids
should go past 90 degrees so they rest open. Vertical doors bounce off their open stop and drift;
`hinge_friction` (0.5 is plenty for a small door) holds a stopped door where it was left, while
a shove still moves it. Keep doors narrow (or use a pair) where the player stands right in
front of them, or they swing into the player. A driven door that stops turning (someone in the way) lets go of its motor and swings free;
the player pushes loose bodies they walk into (`Player.PUSH_FORCE`). If the part of the
cabinet holding the hinge is cut loose (a sawn-off gate post), the hinge moves to that piece
and the door goes with it. `locked` doors don't open; they have to be cut,
either through or along the hinge: the voxels within 2 voxels of the hinge line, on the door
and on the cabinet, hold the hinge, and it breaks when either side keeps less than a quarter
of them. Put the hinge point where the door and cabinet actually meet. Or give the door a
`lock_part` (the vending machine's lock cylinder): it stays locked until half of that part is
cut away, and the prompt says so.

**A part that pulls out** (RAM sticks, a fuse, a cartridge). Give each item its own colours,
mapped to its own `ScrapPart` (two sticks = two parts, so each is priced as a whole one; see
the inline parts in `data/props/pc_case.tres`), and add a `PullOutFeature` with the parts and
the `chance` each is there at spawn (the rest spawn empty, so leave a visible socket). E slides
an item `slide_voxels` straight out, then lets it go on along that line, tossed towards the
player: keep that line clear in the model. Cutting into an item ends the pull; it's salvage.

**A panel that slides off** (a PC side panel, a cover plate). Give it its own colours mapped
to a `VoxelPart` and add a `SlidingPanelFeature`: `slide_voxels` (the prop's model axes), then
`release_velocity` and `release_spin` for how it falls once free, e.g. tipping away from the
prop rather than standing on its edge against it. It doesn't go back on.

**A structure** (fence, pylon, anything big or built from modules). Model the modules in
MagicaVoxel with one shared palette, then make a preset with a `VoxelAssemblySource` placing
them (see `data/props/fence.tres`, modules in `assets/voxels/structures/`). Moving
modules (gates) get their own slots, mapped to a part in `part_map`, plus a
`HingedDoorFeature`. Lattices and mesh (chain-link, pylons) should set `collision_cell` to 2 or
4 on the preset, or exact collision costs thousands of boxes and slows the player near them.

**The building kit** (`data/props/kit/`, models from the generator): stairs, catwalks and
columns that snap together, to build walkways and platforms without touching the assets. All
are indestructible fixtures; place them with `VoxelSpawner`s set to `anchored` and pivot
`ORIGIN` (each preset's `origin_voxels`), with the editor's grid snap at 0.5 m and rotation snap
at 90 degrees. See the yard's `Walkways` node.
- Grid: catwalk decks on whole metres (1, 2, 3 m), tiles 1 x 1 m, origin at the deck's top
  centre. Pieces: `catwalk_straight` (open front and back), `catwalk_end`, `catwalk_corner`,
  `catwalk_t`, `catwalk_cross`. An open side joins another tile or the top of a flight.
- Stairs: 1 m wide, each piece climbs 1 m over 1.5 m along +Z (34 degrees, 5 steps of 20 x 30
  cm), origin at the front edge on the floor; the next piece goes 1 m up and 1.5 m along.
  `stairs_bottom` + `stairs_mid` x n + `stairs_top` (its last tread is a lip level with the deck
  it leads to; the deck's tile centre is 0.5 m further on), or `stairs_single` for 1 m. A
  `PlayerRampFeature` lays a smooth ramp over the nosings on the `player_clip` physics layer
  (only the player collides with it; things land on the real steps).
- Columns: `column_base` (0.84 m, with a foot plate) plus whole `column`s (1 m) end 16 cm under
  a deck, right under its frame. Put them at outer corners; tiles span between them.
- Ladders: rails 0.5 m apart, rungs about 25 cm apart, standing 20 cm off the wall (the wall
  is the ladder's back, -Z; you climb on the +Z side). Origin at the bottom centre of the wall
  line; each piece is 1 m, the next goes 1 m up. `ladder_bottom` + `ladder_mid` x n +
  `ladder_top` (its last rung is level with the landing; its rails go on 1.05 m above it as
  grab handles), or `ladder_single` for 1 m. Against a catwalk: a `catwalk_ladder` tile (an end
  tile with a gap in its +Z railing) with the ladder's wall line on the tile's +Z edge, the top
  piece 1 m under the deck (origin = tile centre + (0, -1, 0.5)). A ladder without a top piece
  can be climbed too (a tank, a tower): the climber stops a metre below its top.
- Safety cage: `ladder_cage` (tiles) and `ladder_cage_top`, the same ladder (origin at the
  bottom centre of the wall line too) inside hoops and straps that clear the player's capsule on
  the climb line; open towards the wall, so stepping off works the same. Start the cage 2 m or
  more up on plain pieces, as on the yard's 6 m lookout.
- Climbing (`LadderClimber` on the player; `LadderFeature` gives each piece a `LadderSegment`:
  the line the climber's feet follow, its stretch and, on a top piece, where they step off; pieces
  on the same line join into one ladder): walk into a ladder facing it with W, or E on its rungs;
  W/S climb (Shift faster); at the top, climbing on steps off onto the landing (a short
  scripted move, if the player fits there); from a landing, E on the top rung climbs down; S at
  the bottom steps off; jump lets go (no walking back on for half a second); a knockback knocks
  the climber off. The torch and grab are put away while climbing, and what was held drops.

**A sound.** To replace a placeholder: open its cue in `data/sounds/` and set `stream` to the new
file (an `AudioStreamRandomizer` for several takes), or for a loop, the `loop_stream` of the
MachineSound in the machine's scene; then delete the placeholder. A loop needs no loop point: it
is cross-faded over itself (`seam_fade`), unless its import settings loop it. A new one-shot: a
`SoundCue` in `data/sounds/`, and a `SignalSound` under the node whose signal should play it. A new
machine: a `MachineSound` under it (`loop_from` is when, in seconds into the start recording, the
loop comes in). A blast's sound is on its `BlastDef`.

**A powered device.** Make a scene with a `PowerDevice` script at its root (`PowerSource`,
`PowerSwitch`, `PowerLamp`, or your own subclass overriding `conducts()`, `is_source()` or
`_on_powered_changed()`), `PowerSocket` markers where cables plug in, and an `Interactable` if
the player uses it. Its origin is the model's minimum corner, so positions match the voxels.
Add it to a prop with an `AttachSceneFeature` and set `required_part`. See `world/power/`.

**A hazard.** Give the dangerous part its own colours, map them to a `VoxelPart`, then make a
scene with an `ExplosiveHazard`, `CookOffHazard`, `GasTankHazard` or `AcidHazard` at its root
(origin = the model's minimum corner), set its `part`, a `BlastDef` from `data/blasts/` (or a
new one), and optionally a warning effect node. Attach it with an `AttachSceneFeature`. See
`world/hazards/`. The HUD marks objects with a live hazard as "explosive!". Tuning goes a long
way: the CRT's implosion is an `ExplosiveHazard` with a small, heatless blast, no fuse and no fireball
(`BlastDef.fire` off: sparks and a flash in `flash_color`; the microwave capacitor's zap too); the
stove's gas flare is a `GasTankHazard` with no thrust, a short jet and a burst pressure it never
reaches. An `AcidHazard` leaks an `AcidPuddle` that bites voxels out of whatever it spreads
under.

**Several parts that look alike** (three vacuum tubes) must each be their own part resource, or
cutting one free counts as a third of a part. Make them inline sub-resources of the preset (see
`data/props/crt_tv.tres`). Parts can be shared between props (the fridge uses the AC unit's
compressor and condenser coil): the same thing salvaged from different machines.

**A cable.** Add a `Wire` (a Path3D) to the level with its first and last points on sockets
(within 10 cm). Cables run in straight lines with 90 degree turns: between two points that don't
line up on one axis the wire adds the corner itself, moving along the axes in `corner_order`
(X then Z then up, by default); place a point at each turn you want, e.g. one at the foot and
one at the top of a wall. Handles are ignored. The editor draws the routed cable in orange.
Each straight run is its own thin body, so long cables are cheap; nothing collides with them
(physics layer "cables"), only the torch and grab see them, and pieces cut loose fall as
scrap. **Buried cables:** draw the cable below the ground (below the wire's `ground_height`, 0
by default; e.g. down to y = -0.1 next to each socket and along underneath). The buried part has
no body: it can't be cut or blasted and always conducts, and `get_buried_route()` reports it for
a scanner; a steel gland plate marks each spot where it comes up, and the editor draws buried
stretches in blue. Vital lines are buried with `data/props/armoured_cable.tres` (indestructible),
so their short risers up to the sockets can't be cut either; cables that may be cut stay on
the surface. It uses `data/props/cable.tres` unless you give it another preset with a
`VoxelPathSource`. Use a
junction box (`data/props/junction_box.tres`, three sockets) where a line splits. A wire
reports its route (`get_route()`), runs (`get_bodies()`) and whether it conducts, for tools
like a future scanner.

**A screen.** Make the content as a normal Control scene (its root fills the screen; lay it out
for the screen's `resolution`, 800x600 by default, with text about 20 px and up). Make a scene
that instances `ui/world_screen/world_screen.tscn` with `content` set and `screen_size` matching
the model's screen recess (keep the aspect of `resolution`), and attach it to the prop with an
`AttachSceneFeature` at the recess, slightly in front of its back face; the screen faces the
model's +Z. Mark the prop's preset `indestructible` if the game needs it. For a screen that
needs power, make the root of that scene a `ScreenDevice` (a PowerDevice) with the screen as a
child, a `PowerSocket` where its cable plugs in, and optionally a mains switch: an
`Interactable` child with a short `reach`, a lever node and an indicator mesh (an OmniLight3D
under the indicator glows with it). See `world/terminals/workshop_terminal_device.tscn`. The
screen's look (glass, glow, faint scanlines, CRT power on/off) is
`ui/world_screen/world_screen.gdshader`. To offer only some
upgrades, instance `ui/terminal/upgrade_panel.tscn` and fill `upgrade_ids`. See
`world/terminals/workshop_terminal_device.tscn` and `data/props/workshop_terminal.tres`.

**A machine's console.** A screen that shows one machine (the parts bin, the crucible) finds it
itself: its content calls `WorldScreen.of(self).find_nearest(Machine.GROUP, 4.0)`, so put the
machine in a group and stand the console within a few meters of it. `world/terminals/
console_device.tscn` is the shared console (screen 0.48 x 0.36 m at 640 x 480, mains switch,
SocketIn on the right and SocketOut on the left, so consoles chain along one cable; power
passes through a console even when it is switched off). Make a scene inheriting it that sets
the Screen's `content`, a preset using `assets/voxels/props/console_post.vox` with the door
feature, and see `parts_bin_console_device.tscn` / `data/props/parts_bin_console.tres`. Rows
of buttons in content should only be rebuilt when what they show changes, never on a timer or
on money changes, or a button can be replaced under the cursor in the middle of a click. The
junk field won't drop junk within `fixture_clearance` of any fixed body, so consoles inside
its ring stay clear.

**A scanner mode.** Write a script extending `ScannerMode` (set `display_name`; build the
overlay as children in `_on_enter()`, free it in `_on_exit()`, update it in `_process` while
`is_showing()`), and add a node with it to `player/tools/scanner/scanner_tool.tscn`. Overlay
materials should render on top (`depth_test_disabled`, additive) and cast no shadows; see
`scan_line.gdshader` and `scan_box.gdshader` (per-instance colour with `instance uniform`).

**An upgrade.** Add an `UpgradeDef` to `data/upgrades.tres` (it shows up on the terminal). If code
needs to read it, add its id to `game/economy/upgrade_id.gd` and read it with
`Upgrades.get_value(UpgradeId.NEW_ONE, base)`.

**A level.** New folder in `levels/`. It needs a floor, light, the player (`player/player.tscn`)
and one instance of `game/gameplay.tscn`; then add a crucible, parts bin, junk field, spawners
and powered props as wanted. The yard's power setup is under its `Power` node.
**Day and night.** `DayNightCycle` (`world/environment/`, a node in the yard with the sun and
the WorldEnvironment assigned) runs a golden-hour day: the sun swings from 25 degrees up
(afternoon) through sunset to 15 below (night) and back through dawn, never midday, once round
the sky per cycle (`cycle_minutes`, default 24; `time_of_day` 0 = afternoon, 0.5 = midnight,
starts at 0.19 = the old fixed sunset). Below the horizon the same light is a dim blue moon on
the other side. Sun colour/energy, sky colours and energy, fog colour, ambient light and
exposure follow the sun's elevation through gradients and curves editable in the inspector
(empty = defaults). It changes its own copy of the environment, applies every 0.25 s, and sets
the sky to incremental updates (full sky re-renders on every change would cost GPU time).
Below 3 degrees it counts as dark (`is_dark()`, `dark_changed`): lamps with `dusk_to_dawn`
(`PowerLamp`; the yard's lamp posts) light only when powered and dark.
For the sun, copy the yard's: 2 shadow splits over 40 m (4 splits drew noticeably more for no
visible gain), `light_angular_distance` 0.5, soft shadow quality Medium (project setting).

## Saving

`SaveGame` (autoload) keeps one save in `user://saves/save.dat`: the player's progress and every
level as it was left. It loads when the level opens and saves every 3 minutes
(`GameSettings.AUTOSAVE_MINUTES`), from the Esc menu and on quitting (not when the editor's Stop
button kills the game). `save.dat.bak` is the save before; New game renames the save to
`save.dat.old`. To work on a level without touching your save, set the project setting
*editor/run/main_run_args* to `-- no-save`.

- **What a level saves** (`WorldSave`): every voxel body as preset + look + place, and only for
  cut ones which voxels are missing (`VoxelDelta`, run lengths). Pieces also say which box of the
  original they cover. Heat, blasts, puddles and crumbs (cut-off bits under 32 voxels without a
  salvage part) are not saved.
- **Level props** are known by their spawner's path. Renaming or moving a spawner to another
  parent makes it a new prop: it spawns again in old saves. Props added to the level later appear
  in old saves. Fixed (anchored) props follow their spawner; loose ones stay where the save has
  them. If a model's shape changes, cut copies of it come back whole and its loose pieces go.
- **A new kind of thing with state:** in the level, join `SaveContext.GROUP` and write
  `save_state(context)` and `load_state(state, context)` (plain values only; refer to a body by
  `context.id_of(body)`). On a prop, the `PropFeature` does it; a scene attached with
  `AttachSceneFeature` just needs the two methods on its root. Add features with `attach()`, so
  they are found again. Reading with `state.get(key, default)` keeps old saves working; for a
  bigger change raise `SaveFile.VERSION` and add the step to `_migrate()`.

## Testing

```
godot --headless --path . res://tests/run_tests.tscn             # every test
godot --headless --path . res://tests/run_tests.tscn -- economy  # only some
godot --headless --path . res://tests/run_tests.tscn -- part=1/2 # every other test (and 2/2)
tools/run_tests.sh [path to godot]                                # both parts, added up
```

The whole suite takes about 10 minutes; part 1 about 6, part 2 about 4.5 (every test prints its time). Run
it once with `VOXEL_NATIVE=0` too when changing voxel code: the GDScript fallback must keep
passing.

Tests are scenes, so autoloads, physics and the real levels work. Each file in `tests/cases/`
ending in `_test.gd` extends `TestCase` and overrides `run()`. `TestCase` has helpers for
real input (`press`, `tap` an action) and for screens (`stand_at_screen`, `look_at_screen`,
`click_on_screen` a button the way the player does). The runner also fails a test that logs
an engine or script error (`ErrorCounter`, an `OS.add_logger` logger): a script error aborts
the function it happens in, which checks may not notice. The exit code is the number of
failed checks; a test file that doesn't load (parse error) counts as one. Keep `tests/` and `tools/` out of exports (Export > Resources > filters) once
there are export presets.

## Conventions

- Static typing everywhere; typed results (`VoxelBath.Result`, `Appraisal.PartCondition`)
  instead of arrays or dictionaries of mixed values.
- No magic strings for input actions, upgrade ids or groups: `InputActions`, `UpgradeId`,
  `VoxelBody.GROUP`, `Player.GROUP`.
- Numbers players or designers tune are exports or data resources; fixed rules are named
  constants.
- New or changed scenes and resources are saved through the Godot editor before committing
  (Godot 4.8 adds node `unique_id`s and resource UIDs that hand-written files lack).
