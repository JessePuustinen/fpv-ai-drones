/*
 * FPV_AI_Drones_fnc_initModule
 * ============================================================
 * Entry-point called by the Eden Module framework.
 *
 * Reads and validates all module attributes, then either:
 *   a) Runs droneLogic on any synced UAV objects, or
 *   b) Calls spawnDrone to create new drones from scratch,
 *   c) Both, if respawning is enabled alongside synced drones.
 *
 * Parameters:
 *   0: Object  — module logic object (_logic)
 *   1: Array   — synced objects (_units)
 *   2: Boolean — activated flag (_activated)
 * ============================================================
 */

params ["_logic", "_units", "_activated"];

// Module only runs on the server and when activated
if (!isServer || !_activated) exitWith {};

/* ── Read & clamp attributes ──────────────────────────────── */

private _droneType      = _logic getVariable ["FPV_AI_Drones_DroneType",            "B_Crocus_AP"];
private _spawnCount     = _logic getVariable ["FPV_AI_Drones_SpawnCount",              1] max 1;
private _respawnDelay   = _logic getVariable ["FPV_AI_Drones_RespawnDelay",             15] max 0;

private _unitKinds      = (_logic getVariable ["FPV_AI_Drones_UnitKinds",               "LandVehicle"]) splitString ",";
private _targetSource   = _logic getVariable ["FPV_AI_Drones_TargetSource",              "vehicles"];
private _allowObjPar    = _logic getVariable ["FPV_AI_Drones_AllowObjectParent",           false];
private _detRange       = _logic getVariable ["FPV_AI_Drones_TargetDetectionRange",        500] max 10;
private _sideFilter     = _logic getVariable ["FPV_AI_Drones_SideFilter",                  "enemy"];

private _searchHeight   = _logic getVariable ["FPV_AI_Drones_InitialSearchHeight",         50] max 5;
private _approachHeight = _logic getVariable ["FPV_AI_Drones_ApproachHeight",                15] max 2;
private _approachSpeed  = _logic getVariable ["FPV_AI_Drones_ApproachSpeed",                  35];     // -1 = max
private _leadMult       = _logic getVariable ["FPV_AI_Drones_LeadMultiplier",                 1.3] max 0.5;

private _customAmmo     = _logic getVariable ["FPV_AI_Drones_CustomAmmo",                    "SatchelCharge_Remote_Ammo"];
private _detRadius      = _logic getVariable ["FPV_AI_Drones_DetonationRadius",                3] max 1;

private _updateInterval = _logic getVariable ["FPV_AI_Drones_UpdateInterval",                  0.2] max 0.05;
private _stuckTimeout   = _logic getVariable ["FPV_AI_Drones_StuckTimeout",                      20] max 5;

/* ── Validate drone class ─────────────────────────────────── */

if !(_droneType isKindOf "Air") then {
    private _msg = format ["[FPV AI Drones] WARNING: '%1' is not an Air vehicle. Defaulting to B_Crocus_AP.", _droneType];
    diag_log _msg;
    _droneType = "B_Crocus_AP";
};

/* ── Build config hash-map ─────────────────────────────────── */

private _cfg = createHashMapFromArray [
    ["droneType",      _droneType],
    ["spawnCount",     _spawnCount],
    ["respawnDelay",   _respawnDelay],
    ["unitKinds",      _unitKinds],
    ["targetSource",   _targetSource],
    ["allowObjParent", _allowObjPar],
    ["detRange",       _detRange],
    ["sideFilter",     _sideFilter],
    ["searchHeight",   _searchHeight],
    ["approachHeight", _approachHeight],
    ["approachSpeed",  _approachSpeed],
    ["leadMult",       _leadMult],
    ["customAmmo",     _customAmmo],
    ["detRadius",      _detRadius],
    ["updateInterval", _updateInterval],
    ["stuckTimeout",   _stuckTimeout],
    ["moduleLogic",    _logic]
];

diag_log format ["[FPV AI Drones] Module initialised — type: %1 | count: %2 | respawn: %3 s",
    _droneType, _spawnCount, _respawnDelay];

/* ── Handle synced drone objects ───────────────────────────── */

private _syncedCount = 0;
{
    if (unitIsUAV _x && {alive _x}) then {
        _syncedCount = _syncedCount + 1;
        [_x, _cfg] spawn FPV_AI_Drones_fnc_droneLogic;
        diag_log format ["[FPV AI Drones] Logic attached to synced drone: %1", _x];
    };
} forEach _units;

/* ── Spawn fresh drones if needed ─────────────────────────── */

if (_syncedCount == 0 || _respawnDelay > 0) then {
    private _toSpawn = if (_syncedCount == 0) then { _spawnCount } else {
        (_spawnCount - _syncedCount) max 0
    };

    for "_i" from 1 to _toSpawn do {
        [_cfg] call FPV_AI_Drones_fnc_spawnDrone;
    };
};
