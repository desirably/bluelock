# safefirstlock — Deadlock / Perception.cx AngelScript workspace

Read this file before touching the project. It is the durable project memory: current state, locked facts, known-bad approaches, and remaining faults. If code and this file disagree, verify with `read_file` / schema / live memory before changing anything.

---

## Paths and entrypoints

- Project root: `C:/Users/pixu8/Documents/My Games/safefirstlock`
- Entry script loaded in Perception: `C:/Users/pixu8/Documents/My Games/bluelock.as`
- Main include graph is rooted from `bluelock.as`; project includes use `safefirstlock/...` paths.
- Always validate included `.as` edits by compiling `C:/Users/pixu8/Documents/My Games/bluelock.as`.
- Important external references:
  - Schema dump: `C:/Users/pixu8/Downloads/dez2/schema-dump/deadlock/`
  - Andromeda reference: `C:/Users/pixu8/Downloads/Andromeda-DeadLock-Base/Andromeda-DeadLock-Base/Andromeda-DeadLock/DeadLock/`
  - VPhys converter: `C:/Users/pixu8/Downloads/vphys_to_opt.py`
  - Citadel OPT builder: `C:/Users/pixu8/Downloads/make_citadel_opt.bat`

---

## Current project status

- Overall state: `bluelock.as` compiles and loads after the S32 duplicate-`run()` fix.
- Working features: attach/module resolution, offset resolver fallback, GUI, config handles, enemy ESP, name ESP, health ESP, dynamic health color, distance ESP, box styles, skeleton ESP, visibility/raycast check, watermark HUD, legit aimbot target selection/tuning, combat FOV circle gating.
- Only dysfunctional feature: **silent aim / rage silent path**. Do not assume any previous silent-aim methodology worked. Do not record it as shipped until validated live and compile-clean.
- Crash mitigation: `features/combat/aim_hook.as` currently keeps `deadlock_aim_hook::install/write_shared/uninstall` as safe compatibility no-ops and disables the previous in-process `CreateMove` shellcode patch path to avoid Deadlock load crashes and Perception unload-after-game-crash writes. Silent aim remains unshipped.
- Functional but not as intended: **wireframe world overlay**. It renders and is optimized enough to use, but the current AS/cache methodology is still not the desired final architecture/aesthetic/perf model.
- Important UX state: enemies master remains a keybind gate, not a checkbox. Child feature controls are intentionally gated through accessor helpers.

---

## Project layout

```text
C:/Users/pixu8/Documents/My Games/
├─ bluelock.as
└─ safefirstlock/
   ├─ WORKSPACE.md
   ├─ globals.as
   ├─ offsets/deadlock.as
   ├─ maps/citadel.opt
   ├─ features/
   │  ├─ offset_resolver.as
   │  ├─ schema_dumper.as
   │  ├─ visibility.as
   │  ├─ box_esp.as
   │  ├─ wireframe.as
   │  ├─ watermark.as
   │  └─ combat/aim.as
   ├─ gui/registration.as
   ├─ threads/on_render.as
   └─ dependencies/
```

Core namespaces:

| File | Namespace | Important functions |
|---|---|---|
| `features/offset_resolver.as` | `deadlock_offsets` | `update()` |
| `features/visibility.as` | `deadlock_vis` | `init()`, `query()` |
| `features/box_esp.as` | `deadlock_esp` | `run()` |
| `features/wireframe.as` | `deadlock_wireframe` | `render()` |
| `features/watermark.as` | `watermark` | `render()` |
| `features/combat/aim.as` | `deadlock_aim` | `run()` |
| `features/schema_dumper.as` | `schema_dumper` | `dump_now()` |
| `gui/registration.as` | `gui` | `initialize()` |

Collision rules:

- Do not include `dependencies/gui/registration.as`; it is the old cs2-base GUI registration and collides with project `namespace gui`.
- Do not include any other `globals.as`; project globals live in `safefirstlock/globals.as`.
- Dependencies are vendored under `safefirstlock/dependencies/`; do not re-add external `cs2-base` include paths.

---

## Main flow

`bluelock.as` init order is intentional:

1. `gui::initialize("bluelock", vector2(500, 380))`
2. Attach `deadlock.exe`.
3. Resolve `engine2.dll`, `client.dll`, `schemasystem.dll` independently.
4. `deadlock_offsets::update()` resolves/falls back offsets.
5. Window + renderer font init.
6. Visibility init / schema dump init path.
7. Register render thread: `thread::register("on_render", on_render, 0)`.

`threads/on_render.as` render order currently includes ESP, wireframe, watermark, GUI/notifications. Keep menu overlay ordering intentional when adding render passes.

---

## Ground-truth offsets and structures

Module bases are ASLR. RVAs are stable until game patches.

| Symbol | Module | RVA / value | Notes |
|---|---|---:|---|
| `dwEntityList` | `engine2.dll` | `0x61FAD8` | `CGameEntitySystem` singleton. Module ownership matters. |
| `dwLocalPlayerPawn` | `client.dll` | `0x37647A0` | Name is misleading: resolves to local controller pointer in this project. |
| `dwViewMatrix` | `client.dll` | `0x3799830` | Matrix table. Current sig targets matrix-getter epilogue. |
| `dwGameRules` | `client.dll` | unresolved | Not required for shipped ESP. |

Entity list:

```text
entity_chunk_stride     = 0x70
entity_ptr_in_chunk     = 0x00
entity_list_first_chunk = 0x10
identity_addr = stored_chunk_ptr + (idx & 0x1FF) * 0x70
pInstance     = ru64(identity_addr)
```

Critical chunk gotcha: the stored chunk pointer is already slot-0 identity base even though it is `true_chunk_base + 8`. Do **not** subtract 8.

`C_CitadelPlayerPawn`:

```text
m_pGameSceneNode  0x330
m_iMaxHealth      0x350
m_iHealth         0x354
m_lifeState       0x35C
m_iTeamNum        0x3F3
m_hOwnerEntity    0x51C
m_vecViewOffset   0x888
m_hController     0x10B0
```

`CGameSceneNode`:

```text
m_hParent         0x70
m_angRotation     0xB8
m_vecAbsOrigin    0xC8
m_bDormant        0x103
```

`CCitadelPlayerController`:

```text
m_iTeamNum        0x3F3
m_hPawn           0x6BC
m_iConnected      0x6EC
m_iszPlayerName   0x6F0
```

Teams: `2 = Amber`, `3 = Sapphire`.

Schema singleton note: `schemasystem.dll` signature `48 89 05 ?? ?? ?? ?? 48 8B 05` finds `CSchemaSystem*`, but type-scope vector walk is currently unreachable/cosmetic. Fallback offsets cover runtime.

---

## Locked ESP methodology

Hero filtering is controller-first with pawn back-reference. Do not replace with RTTI or pawn-side heuristics.

```text
for ci in 1..64:
    ctlr = resolve_ent(entity_list, ci)
    skip null and local controller
    hPawn = ru32(ctlr + 0x6BC)
    pawn = resolve_ent(entity_list, hPawn & 0x7FFF)
    hCtlrBack = ru32(pawn + 0x10B0) & 0x7FFF
    require hCtlrBack == ci
    require team in {2,3}
    skip same team when local team is known
    read health/life/scene/dormant/projection
    draw enabled child features
```

Why this is locked: buildings, towers, shrines, inhibitors, and stale controller slots can carry valid-looking handles. Controller-first + `m_hController` back-reference is the proven O(1) hero filter.

---

## Shipped feature state

### Visual ESP

- Box ESP: visible/occluded color support, gated by enemies master + box active.
- Box styles: `normal`, `corner`, `circle`; circle is projected ground ring around target feet.
- Name ESP: reads `CCitadelPlayerController.m_iszPlayerName` at `ctlr+0x6F0`.
- Distance ESP: own checkbox/colorpicker, renders `Xm` below box from local-feet to target-feet using `units / 52.5`.
- Health ESP: 3 px vertical bar directly left of box, 2 px gap, bottom-up fill from `health / max_hp`.
- Dynamic Health: optional red→orange→green interpolation for health bar fill; damage text remains small white damage-only text.

### Skeleton ESP

Final shipped architecture:

- Reads `pawn+0x330 → scene+sn_m_modelState → CModelState`.
- Reads `ms_pBoneArray`, `ms_pModel`, `mdl_boneNames`, `mdl_numBones`, `bone_stride` from `offsets/deadlock.as`.
- Resolves bone names per model and caches by `model_ptr`.
- Requires both pelvis and head; non-hero rigs are skipped safely.
- Draws connected line skeleton only; no per-bone dots.
- Head is a small circle at actual head-bone screen position: `clamp(box_h * 0.075, 2.5, 11.0)`.
- Debug logger prints missing slot names once per model; add aliases to `BONE_NAMES` in `box_esp.as` if new hero rigs drift.

Skeleton offsets:

```text
sn_m_modelState = 0x150
ms_pBoneArray   = 0x80
ms_pModel       = 0xA0
mdl_boneNames   = 0x168
mdl_numBones    = 0x170
bone_stride     = 0x20
```

Topology:

```text
spine: 0-1, 1-2, 2-3, 3-4
neck: 4-5, 5-head-circle
R arm: 4-7, 7-8, 8-9
L arm: 4-10, 10-11, 11-12
R leg: 0-13, 13-14, 14-15
L leg: 0-16, 16-17, 17-18
```

### Visibility check

- File: `features/visibility.as`, namespace `deadlock_vis`.
- Methodology: offline Source 2 physics parse → `.opt` → AS async loader → BVH → Möller-Trumbore raycast.
- Runtime: `deadlock_vis::query(from, to)` returns visible/occluded state. `box_esp` uses it for ESP colors.
- Current map file: `C:/Users/pixu8/Documents/My Games/safefirstlock/maps/citadel.opt`.
- Final known geometry: 122 MB, 33,790 meshes, 3,375,517 triangles.
- Loader/BVH build takes ~45s on background thread; during load, ESP falls through visible.
- All `[vis]` normal logs must be gated behind `gui::config::misc::debug_logger`; only `log_error` is unconditional.

Regeneration procedure:

1. Run or update `C:/Users/pixu8/Downloads/make_citadel_opt.bat`.
2. Ensure the Python converter invocation includes `--include-hulls`; without it walls are missing.
3. Equivalent command: `py C:/Users/pixu8/Downloads/vphys_to_opt.py --include-hulls -v`.
4. Verify `failed=0` and roughly `meshes=33k`, `tris=3.4M`.
5. Copy output to `safefirstlock/maps/citadel.opt` and reload.

Critical historical root cause: phys DMX files alone only cover floors/ceilings/terrain. Wall/interior collision is in ~10k hull DMX files. Missing `--include-hulls` caused the old “always visible” failure.

### Wireframe world overlay

Status: **functional but not as intended**.

- File: `features/wireframe.as`, namespace `deadlock_wireframe`.
- UI lives in Visuals → `world` container: master checkbox, colorpicker, rainbow mode, density slider.
- Current implementation is GPU-batched and async-cell-cached:
  - VB stores raw world-space `float3` positions.
  - Vertex shader applies current view matrix.
  - Cache rebuild runs on low-priority worker using double buffers and atomic swap.
  - Radius follows local pawn origin; current visible ring is about 65 m.
  - Density decimates after radius-culling survivors for uniform ring coverage.
- Current top-level knobs: `MIN_EDGE_LEN2=110*110`, `MAX_EDGE_LEN2=8000*8000`, `CACHE_RADIUS_2=3800*3800`, `CELL_SIZE=512`, `MAX_VERTS=131070`.
- Backlog: desired overhaul may use better spatial hash/cell→tri lists, improved aesthetics, distance alpha, or compute path. Do not claim this feature is final.

Known wireframe dead ends:

- Per-edge `renderer::line::draw` loop destroyed frame time.
- Per-frame AS `source2_world_to_screen` over huge tri sets is too CPU-heavy.
- Memory-order stride over global tri array caused density to fill model-contiguous clusters instead of uniform nearby coverage. Keep radius-first survivor decimation unless replacing with a measured better approach.

### Watermark HUD

- File: `features/watermark.as`.
- Registered under Misc/settings as HUD elements multiselect.
- Renders draggable HUD with fixed order: watermark → rtt → fps → time.
- RTT currently displays placeholder `rtt: --ms`; replace only after RTT source is resolved.
- Position is session-only, not persisted.

### Combat / aim

- File: `features/combat/aim.as` with UI in `gui/registration.as` combat tab.
- Legit aim currently works with closest-to-crosshair selected hitgroup logic.
- Hitgroup multiselect evaluates all selected slots; no first-selected/head-only break.
- Priority hitgroups are priority ordering, not exclusivity: priority-selected slots are evaluated first, then remaining selected hitgroups as fallback.
- Aim FOV slider is clamped to `1.0–50.0` with `0.1` step.
- Smoothing max is `35.0`.
- Combat FOV circle must require both active aim state and `draw fov` checkbox. It must not draw after load while aim features are disabled.
- Recent load blocker fixed: avoid duplicated `void run()` in `aim.as`; run prologue computes `legit_active` / `rage_active`, calls `draw_fov_circle(legit_active || rage_active)`, then returns idle when both inactive.
- Silent aim is the only dysfunctional project feature. Do not mark it working without compile validation and explicit user-confirmed in-game behavior.

---

## GUI and config rules

- Enemies master switch is deliberately a keybind (`TOGGLE`, key `0`, default false). Do not convert it to a checkbox.
- `CKeybind` with `mode=TOGGLE`, `key=0`, `default_state=true` is a permanent-on trap. Never use that pattern.
- Every visual child active helper should short-circuit through `enemies_master_active()`.
- Visuals tab layout:
  - `enemies` container: enemy ESP features.
  - `world` container: wireframe overlay.
  - `self` container: reserved; FOV changer backlog belongs here.
- Notification font is Bricolage. `renderer::fonts::initialize()` intentionally only creates `BRICOLAGE`.
- Do not restore Tahoma embedded byte arrays or old CS2 weapon fonts.
- Welcome notification is ephemeral `notifications::create("welcome to firstlock")`; do not revert to persistent closeable banner.
- Header identity block was removed from `dependencies/gui/containers/window.as`; do not re-add username/role block.
- Dump-schema GUI button was removed. `schema_dumper::dump_now()` still runs once from init; do not re-add the button.
- Schema `scopes not located` path should stay silent/cosmetic.

---

## Known-bad methodology and dead ends

### Entity / offsets

- `entity_chunk_stride = 0x78` is wrong. Correct stride is `0x70`.
- Do not subtract 8 from stored entity-list chunk pointer.
- `probe_entity_stride()` is disabled because it landed on unrelated code and clobbered stride to `0x10`.
- `m_hController != 0xFFFFFFFF` is not a hero filter; buildings can pass it.
- `dwEntityList` belongs to `engine2.dll`, not `client.dll`.
- `dwLocalPlayerPawn` is treated as local controller pointer here despite the name.
- Old `dwViewMatrix` sig landed in `.rdata` string data (`ERopeClimb_None`). Keep the current matrix-getter epilogue sig.

### AngelScript / Perception

- Local reference aliases like `proc_t &proc = globals::process.proc;` are illegal AngelScript. Inline `globals::process.proc.method()` or pass refs only as function parameters.
- Arrays do not have `clear()`; use `resize(0)`.
- Script classes in arrays should be values, not nullable handles, unless the existing code already uses handles safely.
- After editing any included `.as`, validate `bluelock.as`, fix errors, and revalidate.

### Visibility / map parsing

- Do not pursue an engine `TraceShape` hook for vischeck; shipped method is external map raycast.
- Do not regenerate `.opt` without hulls. Phys-only = missing walls = always visible.
- Do not spam `[vis]` logs without debug logger gate.

### Skeleton

- Index-only bone dots caused phantom tails / weapon attachment dots.
- Nearest-neighbor line skeleton caused cross-body edges and spider-webbing.
- Final method is name-resolved bones + fixed topology. Preserve it.
- CStrongHandle model deref that worked: `mdl_ptr = ru64(strong_handle_addr)`; no resource-system walk needed.

### Wireframe

- Raw per-line draw calls are not acceptable.
- AS-side per-frame projection of massive triangle sets is not acceptable.
- Density must be applied after radius survivor filtering, not as a stride over the global tri array.

### Combat

- Hitgroup selection must not break on first selected slot; compare all selected candidate bones by screen distance.
- Priority hitgroups must not become exclusive filters; they only affect candidate ordering.
- FOV circle must not render unless draw-FOV is enabled and an aim state is active.
- Be careful around `aim.as::run()` prologue; a previous diff duplicated `void run()` and broke script load.

---

## Backlog

- Silent aim: dysfunctional. Needs a fresh, verified approach if user continues it; do not reuse unvalidated dead ends or call it working prematurely.
- Wireframe: functional but not intended/final. Improve architecture/aesthetics only with measured validation.
- FOV changer: belongs in Visuals → `self` container; needs Deadlock FOV offset scan (`m_flCameraFOV` / `m_iFOV` not resolved).
- RTT for watermark: replace placeholder after a reliable RTT source is found.
- Config persistence polish, especially session-only HUD position if requested.
- Multi-map support: detect current map and select `maps/<name>.opt`; currently hardcoded to `citadel.opt`.
- Optional visibility optimization: cache BVH to disk or move raycast to native extension only if AS cost becomes a proven issue.

---

## Workflow rules for future AI sessions

1. Read this file first.
2. Read relevant source files before editing; never rely on memory.
3. If user references `.md` files, read them before work.
4. Use absolute Windows paths in tool calls.
5. Use `replace_lines`, `insert_lines`, `delete_lines` as primary edit tools when line numbers are known.
6. Use `create_file` only for intentional full-file rewrite/creation.
7. Do not add code comments unless the user asks.
8. Validate `C:/Users/pixu8/Documents/My Games/bluelock.as` after any `.as` edit.
9. If validation fails, fix it immediately and revalidate until clean.
10. Update this file only for durable facts, shipped feature state, new offsets, or known-bad methodology. Do not add ephemeral session chatter.
11. For bug reports, verify root cause against source/schema/live data before editing when practical.
12. After tool use, update working notes with changed files, validation state, and critical facts.

