# FPV AI Drones — ArmA 3 Mod

Autonomous FPV kamikaze drone modules for the Eden Editor. Drones pursue
enemy targets using a realistic four-phase AI state machine and detonate
on impact with configurable explosives.

## Requirements

- ArmA 3
- [CBA_A3](https://steamcommunity.com/sharedfiles/filedetails/?id=450814997)

## Modules

| Module | Display Name | Default Target |
|--------|-------------|----------------|
| `FPV_AI_Drones_Module`       | FPV AI Drones              | LandVehicle, Car, Tank |
| `FPV_AI_Drones_AT_Module`    | FPV AI Drones - Anti-Tank  | Tank, APC, Car, LandVehicle |
| `FPV_AI_Drones_AP_Module`    | FPV AI Drones - Anti-Personnel | Man |

All modules appear under the **Effects** category in the Eden Editor module list.

---

## Installation

1. Copy the `fpv_ai_drones` folder into your ArmA 3 mod folder, e.g.:
   `...\SteamApps\common\Arma 3\@FPV_AI_Drones\addons\fpv_ai_drones\`
2. Pack with a PBO tool (e.g. PBO Manager, Mikero's Tools) or load the folder
   directly using `-mod=@FPV_AI_Drones` for development.
3. Load CBA_A3 alongside this mod.

---

## Drone AI — Phase Machine

Each drone runs through four phases:

```
SEARCH → ACQUIRE → TERMINAL → DETONATE
```

| Phase    | Behaviour |
|----------|-----------|
| SEARCH   | Spiral patrol at search height, scanning for targets |
| ACQUIRE  | Descends to approach altitude, flies intercept course with lead prediction |
| TERMINAL | Commits to dive — flyInHeight near ground, max speed, tracks target position |
| DETONATE | Spawns configured explosives at impact point, destroys drone |

`setVelocity` is **never used** — only `flyInHeight` + `doMove` drive the flight.
The ArmA flight model handles all banking and turning, preventing the "guided missile" feel.

---

## Module Parameters

### Common to all modules

| Parameter | Description | Default |
|-----------|-------------|---------|
| Drone Class | Class name of drone vehicle | `B_Crocus_AP` |
| Number of Drones | How many drones this module manages | 1 |
| Respawn Delay (s) | Seconds before drone respawns; 0 = disabled | 15 |
| Target Types | Comma-separated `isKindOf` strings | varies |
| Target Pool | `allUnits` or `vehicles` pool | varies |
| Allow Object Parent | Target units inside vehicles | false/true |
| Detection Range (m) | Max distance to begin pursuit | 500 |
| Side Filter | Whose side to attack (enemy/west/east/guerrilla/civilian) | enemy |
| Search Altitude (m AGL) | Patrol altitude while searching | 30-50 |
| Approach Altitude (m AGL) | Height during terminal approach | 10-20 |
| Approach Speed (m/s) | Cruising speed during pursuit; -1 = max | 30-40 |
| Intercept Lead Multiplier | How far ahead of moving target the drone aims | 1.2-1.4 |
| Warhead Class(es) | Comma-separated ammo class names | `SatchelCharge_Remote_Ammo` |
| Detonation Radius (m) | 3D detonation trigger distance | 2-3 |
| Guidance Update Interval (s) | How often drone re-evaluates target/path | 0.15-0.2 |
| Stuck Recovery Timeout (s) | Time before stuck pursuit is abandoned | 15-25 |

---

## Synchronisation

Sync an existing UAV unit to the module and the drone logic will attach to
that unit instead of spawning a new one. Useful for scripted scenarios where
you want precise placement.

---

## Custom Ammo Examples

| Ammo Class | Effect |
|------------|--------|
| `SatchelCharge_Remote_Ammo` | Large explosion, good vs armour |
| `DemoCharge_Remote_Ammo`    | Medium explosion, good vs infantry |
| `SatchelCharge_Remote_Ammo,DemoCharge_Remote_Ammo` | Both — maximum carnage |
| `B_IR_Grenade`              | Marking only — useful for testing |

---

## Tips

- **Anti-Tank**: Use `SatchelCharge_Remote_Ammo`, reduce Search Altitude to 30 m, set Target Pool to `vehicles`.
- **Anti-Personnel**: Use `DemoCharge_Remote_Ammo`, set Target Pool to `allUnits`, increase Detonation Radius to 2 m.
- **Swarm defence scenario**: Place multiple modules with different UnitKinds — one targeting vehicles, one targeting infantry — for layered pressure.

---

## File Structure

```
fpv_ai_drones/
├── config.cpp                    — CfgPatches, CfgFunctions, CfgVehicles
├── mod.cpp                       — Mod metadata
├── $PBOPREFIX$                   — PBO prefix
└── functions/
    ├── fn_initModule.sqf         — Module init: reads attributes, dispatches drones
    ├── fn_spawnDrone.sqf          — Drone creation, crew AI config, respawn EH
    └── fn_droneLogic.sqf           — Core AI phase machine (runs per drone)
```

---

## Changelog

### v2.0
- Refactored to HashMap-based config passing (clean API instead of positional arrays)
- Added configurable SideFilter (enemy/west/east/guerrilla/civilian)
- Added SpawnCount for multiple drones per module
- Removed setVelocity from pursuit — pure flyInHeight + doMove flight model
- Fixed target finding: side filter now passed correctly through helper closures
- Fixed detonation: uses createVehicle with ammo class array instead of _x createVehicle
- Added small-arms damage reduction (HandleDamage EH, 30% non-explosive)
- Added server-side guard in initModule (!isServer check)
- Improved TERMINAL phase: dual detonation check (3D + horizontal proximity)
