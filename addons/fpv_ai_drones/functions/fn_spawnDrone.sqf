/*
 * FPV_AI_Drones_fnc_spawnDrone
 * ============================================================
 * Creates one drone vehicle and its crew, configures their AI,
 * then hands off to droneLogic via CBA_fnc_waitAndExecute.
 *
 * Also attaches a Killed EH for respawning if respawnDelay > 0.
 *
 * Parameters:
 *   0: HashMap — configuration (from initModule)
 *
 * Returns: Object — the spawned drone (objNull on failure)
 * ============================================================
 */

params ["_cfg"];

private _droneType    = _cfg getOrDefault ["droneType",      "B_Crocus_AP"];
private _searchHeight = _cfg getOrDefault ["searchHeight",   50];
private _respawnDelay = _cfg getOrDefault ["respawnDelay",   15];
private _logic        = _cfg getOrDefault ["moduleLogic",    objNull];

/* ── Determine spawn position ─────────────────────────────── */

private _spawnPos = if (!isNull _logic) then {
    getPosATL _logic
} else {
    [worldSize / 2, worldSize / 2, 0]
};

// Spawn well above the terrain so the engine doesn't clip on creation
private _spawnAGL = (_spawnPos select 2) + _searchHeight + 20;
private _spawnPos3D = [_spawnPos select 0, _spawnPos select 1, _spawnAGL];

/* ── Create vehicle ──────────────────────────────────────── */

private _drone = createVehicle [_droneType, _spawnPos3D, [], 0, "FLY"];

if (isNull _drone) exitWith {
    diag_log format ["[FPV AI Drones] ERROR: createVehicle failed for class '%1'.", _droneType];
    objNull
};

createVehicleCrew _drone;

/* ── Configure crew AI ───────────────────────────────────── */
// Crew AI is stripped to the minimum — the SQF logic drives everything.

{
    _x disableAI "AUTOCOMBAT";
    _x disableAI "FSM";
    _x disableAI "SUPPRESSION";
    _x disableAI "COVER";
    _x enableAI  "MOVE";
    _x enableAI  "TARGET";
    _x setBehaviour  "CARELESS";
    _x setCombatMode "RED";
    _x setSkill 1;
    _x allowFleeing 0;
    _x setUnitPos "UP";
} forEach (crew _drone);

/* ── Configure drone vehicle AI ──────────────────────────── */

_drone setBehaviour  "CARELESS";
_drone setCombatMode "RED";
_drone setSkill 1;
_drone enableAI  "ALL";
_drone disableAI "AUTOCOMBAT";
_drone disableAI "FSM";
_drone setSpeedMode "FULL";
_drone flyInHeight _searchHeight;
_drone allowFleeing 0;

/* ── Small-arms damage reduction ─────────────────────────── */
// Returns 30% of incoming damage from non-explosive projectiles so that
// light fire doesn't trivially kill the drone mid-approach.
_drone addEventHandler ["HandleDamage", {
    params ["_unit", "_selection", "_damage", "_source", "_projectile"];
    if (_projectile != "" && {
        getNumber (configFile >> "CfgAmmo" >> _projectile >> "explosive") < 0.5
    }) then {
        _damage * 0.3
    } else {
        _damage
    };
}];

/* ── Store config for respawn EH ─────────────────────────── */

_drone setVariable ["FPV_AI_Drones_Cfg", _cfg, false];  // local ref only

diag_log format ["[FPV AI Drones] Spawned '%1' at %2 (AGL %3 m).",
    _droneType, _spawnPos select [0, 2], _spawnAGL];

/* ── Attach respawn EH ───────────────────────────────────── */

if (_respawnDelay > 0) then {
    _drone addEventHandler ["Killed", {
        params ["_unit"];
        private _cfg          = _unit getVariable ["FPV_AI_Drones_Cfg", createHashMap];
        private _respDel      = _cfg getOrDefault ["respawnDelay", 10];

        if (_respDel <= 0) exitWith {};

        diag_log format ["[FPV AI Drones] Drone killed — respawning in %1 s.", _respDel];

        [{
            params ["_cfg"];
            [_cfg] call FPV_AI_Drones_fnc_spawnDrone;
        }, [_cfg], _respDel] call CBA_fnc_waitAndExecute;
    }];
};

/* ── Start logic after one frame ─────────────────────────── */

[{
    params ["_drone", "_cfg"];
    if (!isNull _drone && {alive _drone}) then {
        [_drone, _cfg] spawn FPV_AI_Drones_fnc_droneLogic;
    };
}, [_drone, _cfg], 0.1] call CBA_fnc_waitAndExecute;

_drone
