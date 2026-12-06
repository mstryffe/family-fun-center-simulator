# Project Context: Family Fun Center Manager

Place this file at `.github/copilot-instructions.md` in the repo root.

## Project summary

A 3D first-person management simulator built in **Godot 4.7** using **GDScript**. The player runs a family fun center (arcade, snack bar, party rooms, attractions such as bowling, laser tag, and mini golf). Core loop: **earn money -> buy/place attractions and stock -> hire staff -> raise guest satisfaction -> expand -> earn more.** The player also does small hands-on tasks (restocking, cleaning, fixing broken machines, serving food) that make the loop feel physical.

Target: PC first. Solo developer. Favor simple, maintainable solutions over clever ones.

## Goals

1. Ship a small **vertical slice** first: one room, a few arcade machines, one snack counter, guests who arrive, play, buy, and leave, plus money, a day clock, and an end-of-day summary.
2. Everything content-like (machines, food, staff, guest types, upgrades) must be **added through data, not code**.
3. Systems should be **decoupled** so features can be added or removed without breaking others.
4. Save/load must always work. Treat it as a requirement from the start, not a later feature.

## Tech and style rules

- Godot 4.7, GDScript only. Use static typing everywhere: typed variables, parameters, return types, typed arrays (`Array[ItemData]`).
- Follow the official GDScript style guide: `snake_case` for functions/variables/files, `PascalCase` for classes and nodes, `UPPER_SNAKE_CASE` for constants and enum values.
- Use `class_name` for reusable scripts and Resources.
- Use `@export` for tunable values and `@onready` for node references. Prefer `%UniqueName` nodes over long `get_node` paths.
- Prefer **signals** over direct references between systems. "Call down, signal up": parents call children; children emit signals to parents.
- No magic numbers. Put tunables in Resources or named constants.
- Keep scripts small and single-purpose. If a script passes ~300 lines, suggest splitting it.
- Do not use deprecated Godot 3 syntax (`yield`, `onready var`, `export var`, `connect("signal", obj, "method")`). Use Godot 4 APIs (`await`, `@onready`, `@export`, `signal.connect(callable)`).
- Add brief doc comments (`##`) to public functions and exported properties.

## Architecture

### Project layout

```
res://
  autoload/        # Singletons (see below)
  data/            # .tres Resource instances (machines, foods, staff, upgrades)
  resources/       # Resource class definitions (.gd with class_name)
  scenes/
    world/         # Rooms, attractions, props
    actors/        # Player, guests, staff
    ui/            # Menus, HUD, management screens
  scripts/         # Scripts not tied to a single scene
  assets/          # Models, textures, audio
  tests/           # Test scripts
```

### Autoloads (singletons)

Keep this list short. Each owns one responsibility and exposes signals.

- `GameClock`: time of day, day count, open/close hours. Emits `hour_changed`, `day_started`, `day_ended`.
- `Economy`: money, income/expense ledger, price calculations. Emits `money_changed`, `transaction_recorded`.
- `Reputation`: aggregate guest satisfaction and center rating. Emits `rating_changed`.
- `SaveManager`: serialize/deserialize all game state.
- `EventBus` (optional): global signals for cross-system events when direct signals would create tight coupling.

Autoloads must **not** hold references to specific scene nodes.

### Data-driven content

Define content as custom `Resource` classes and instance them as `.tres` files:

- `AttractionData` (name, price per play, capacity, duration, footprint size, reliability, upkeep, mesh/scene, unlock cost, appeal by age group)
- `ShelfItemData` (stable ID, item type, price, visual dimensions, shelf/box footprint, box quantity); specialize as `FoodItemData` for eating time and hunger satiation
- Shelves declare accepted item types so food, prizes, and future shelf goods can share stocking logic without mixing categories
- `StaffRoleData` (name, wage, skills, tasks it can perform)
- `GuestTypeData` (age group, budget range, preferences, patience, group size)
- `UpgradeData` (cost, prerequisites, effects)

When asked to add content, create a new `.tres`/data entry rather than adding code branches. Never hardcode per-item behavior with `if item.name == "..."`.

### Interaction system

- First-person `CharacterBody3D` player with a camera-mounted `RayCast3D`.
- All interactables share one contract (a base script or group) with `get_prompt() -> String`, `can_interact(player) -> bool`, and `interact(player) -> void`.
- The player never needs to know the concrete type of what it interacts with.

### Placement / build mode

- Grid-snapped placement with rotation steps, a ghost preview (valid = green, blocked = red), and an overlap check before confirming.
- Placed objects are stored as **data** (data id, transform, state) so they can be saved, loaded, and rebuilt. Scene nodes are views of that data.
- Support selling/moving placed objects with a refund rule defined in data.

### Guests and staff (NPCs)

- Use `NavigationAgent3D` with navmesh. Drive behavior with a **simple state machine** (e.g., Arrive -> Choose Activity -> Walk -> Wait in Queue -> Use -> Pay/Spend -> Leave).
- Guests have needs/stats (fun, hunger, patience, money) that decay or change over time and drive choices. Keep logic cheap: guests are not individually smart.
- Guests choose attractions using weighted scoring from data (appeal, price, queue length, distance), not hardcoded rules.
- Staff perform tasks from a shared task queue (restock, clean, repair, run attraction). Staff roles are data.
- Design for 100+ guests: avoid per-frame work where timers or events will do, and simulate detailed behavior only near the player when possible.

### Attractions and machines

- Each attraction is a scene with a script that uses an `AttractionData` resource.
- States: Idle, In Use, Broken, Needs Cleaning/Restock. Breakdowns and maintenance feed the gameplay loop.
- Attractions report income through `Economy`, never by editing money directly.

### UI

- Built with `Control` nodes. **UI reads from data and signals; it never owns game state.**
- Management screens (pricing, staff, upgrades, finances, end-of-day report) must work without the 3D world loaded where possible, to make them easy to test.

### Save/load

- All persistent state lives in Resources or plain dictionaries with an explicit `to_dict()` / `from_dict()` pattern.
- Include a **save version number** and write migration code when the format changes.
- Do not store node paths or live node references in save data. Store ids.

## Performance guidelines

- Use `MultiMeshInstance3D` for large numbers of identical props.
- Use simple collision shapes. Bake lighting (`LightmapGI`) for static interiors.
- Avoid `get_node`, `find_children`, and group lookups in `_process`. Cache references.
- Prefer timers, signals, and event-driven updates over polling.

## What to avoid

- Do not put game logic in UI scripts.
- Do not create new autoloads without a strong reason; ask first.
- Do not use global mutable state outside the defined autoloads.
- Do not add third-party plugins or addons without being asked.
- Do not rewrite or reformat unrelated code when making a change.
- Do not use hardcoded scene paths scattered through scripts. Use exported `PackedScene` references or constants.

## Working agreements for Copilot

- When asked to implement a feature, **match the existing patterns** in the project before inventing new ones.
- If a request would conflict with the architecture above, say so and suggest the compliant alternative.
- When creating a new system, also list the signals it emits, the data resources it needs, and what must be added to save/load.
- Keep changes small and scoped to the request. Explain non-obvious decisions in a short comment.
- When unsure about a Godot 4.7 API, say so rather than guessing a method name.

## Current milestone

**Vertical slice:** walk around one room, interact with objects, place an arcade machine from a menu, have guests spawn and play it, earn money, see the day clock advance, and view an end-of-day summary. Save and load this state.

**Status:** implemented in the current project; validation and gameplay polish remain.
