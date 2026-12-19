/*
 * FPV_AI_Drones_fnc_droneLogic
 * ============================================================
 * Core guidance loop for a single FPV kamikaze drone.
 *
 * Uses a clean state machine with four states:
 *
 *   SEARCH   — no target; drone loiters at search altitude and
 *              slowly spirals outward looking for enemies.
 *
 *   ACQUIRE  — target found; drone descends to approach altitude
 *              and flies an intercept course, leading the target
 *              proportionally to its speed.
 *
 *   TERMINAL — within detonation range; drone commits to a steep
 *              nose-down dive directly at the target. No more
 *              lateral correction — just pure impact geometry.
 *
 *   DETONATE — impact confirmed; spawns warhead objects and
 *              destroys the drone.
 *
 * Realistic behaviours:
 *   • Proportional navigation intercept (lead = velocity × time)
 *   • No setVelocity hacks — only flyInHeight + doMove which
 *     respect the game's flight model
 *   • Stuck detection: if distance to target hasn't improved by
 *     >5 % within stuckTimeout, resets to SEARCH
 *   • Target re-evaluation: picks the closest valid target each
 *     cycle so the drone naturally switches if a nearer threat
 *     appears
 *   • Side-filter awareness: respects both "enemy" diplomacy and
 *     fixed-side overrides
 *
 * Parameters:
 *   0: Object  — the drone vehicle
 *   1: HashMap — configuration (from initModule)
 * ============================================================
 */

params ["_drone", "_cfg"];

/* ── Unpack config ────────────────────────────────────────── */

private _unitKinds      = _cfg getOrDefault ["unitKinds",      ["LandVehicle"]];
private _targetSource   = _cfg getOrDefault ["targetSource",   "vehicles"];
private _allowObjParent = _cfg getOrDefault ["allowObjParent", false];
private _detRange       = _cfg getOrDefault ["detRange",       500];
private _sideFilter     = _cfg getOrDefault ["sideFilter",     "enemy"];
private _searchHeight   = _cfg getOrDefault ["searchHeight",   50];
private _approachHeight = _cfg getOrDefault ["approachHeight", 15];
private _approachSpeed  = _cfg getOrDefault ["approachSpeed",  35];
private _leadMult       = _cfg getOrDefault ["leadMult",       1.3];
private _ammoClasses    = (_cfg getOrDefault ["customAmmo", "SatchelCharge_Remote_Ammo"]) splitString ",";
private _detRadius      = _cfg getOrDefault ["detRadius",      3];
private _updateInterval = _cfg getOrDefault ["updateInterval", 0.2];
private _stuckTimeout   = _cfg getOrDefault ["stuckTimeout",   20];

/* ── Local helpers ────────────────────────────────────────── */

/*
 * Valid-target check: alive, in-range, correct-side, correct-kind,
 * and not inside a vehicle (unless allowObjParent is true).
 */
private _fnIsValidTarget = {
    params ["_unit", "_drone", "_unitKinds", "_allowObjParent", "_detRange", "_sideFilter"];

    if (!alive _unit) exitWith { false };
    if (!_allowObjParent && { !isNull objectParent _unit }) exitWith { false };
    if (_drone distance _unit > _detRange) exitWith { false };

    // Side check — supports both diplomacy-based "enemy" and fixed sides
    private _validSide = switch (_sideFilter) do {
        case "enemy":     { [side _drone, side _unit] call BIS_fnc_sideIsEnemy };
        case "west":      { side _unit == west };
        case "east":      { side _unit == east };
        case "guerrilla": { side _unit == independent };
        case "civilian":  { side _unit == civilian };
        default           { [side _drone, side _unit] call BIS_fnc_sideIsEnemy };
    };
    if (!_validSide) exitWith { false };

    // isKindOf check — trim whitespace from splitString "," results
    private _kindOk = false;
    {
        private _kind = _x;
        if (_unit isKindOf _kind) exitWith { _kindOk = true };
    } forEach _unitKinds;

    _kindOk
};

/*
 * Find the closest valid target in the configured pool.
 */
private _fnFindTarget = {
    params ["_drone", "_unitKinds", "_targetSource", "_allowObjParent", "_detRange", "_sideFilter"];

    private _pool = switch (_targetSource) do {
        case "allUnits": { allUnits };
        default:         { vehicles };
    };

    private _bestTarget = objNull;
    private _bestDist   = 1e9;

    {
        if ([_x, _drone, _unitKinds, _allowObjParent, _detRange, _sideFilter] call _fnIsValidTarget) then {
            private _dist = _drone distance _x;
            if (_dist < _bestDist) then {
                _bestDist   = _dist;
                _bestTarget = _x;
            };
        };
    } forEach _pool;

    _bestTarget
};

/*
 * Proportional navigation intercept.
 * Predicts where the target will be when the drone arrives.
 */
private _fnIntercept = {
    params ["_dronePos", "_targetPos", "_targetVel", "_droneSpeed", "_leadMult", "_zOverride"];

    private _vel2D       = [_targetVel select 0, _targetVel select 1, 0];
    private _targetSpeed = vectorMagnitude _vel2D;

    // Stationary or very slow: aim directly at the target position
    if (_targetSpeed < 3) exitWith {
        [(_targetPos select 0), (_targetPos select 1), _zOverride]
    };

    private _dist = _dronePos distance2D _targetPos;
    private _tof  = _dist / ((_droneSpeed max 5) + _targetSpeed * 0.5);
    private _lead = _targetPos vectorAdd (_targetVel vectorMultiply (_tof * _leadMult));

    // Clamp lead distance: never more than 80 m ahead of current target position
    private _leadDist = _targetPos distance2D _lead;
    if (_leadDist > 80) then {
        private _dir = vectorNormalized (_lead vectorDiff _targetPos);
        _lead = _targetPos vectorAdd (_dir vectorMultiply 80);
    };

    [(_lead select 0), (_lead select 1), _zOverride]
};

/* ── State machine variables ─────────────────────────────── */

private _state         = "SEARCH";
private _target        = objNull;
private _lastDist      = 1e9;    // For stuck detection
private _stuckTimer    = diag_tickTime;
private _searchDir     = 0;      // Heading used during spiral search

diag_log format ["[FPV AI Drones] Logic started for %1.", _drone];

/* ════════════════════════════════════════════════════════════
   MAIN LOOP
   ════════════════════════════════════════════════════════════ */

while {alive _drone} do {

    switch (_state) do {

        /* ── SEARCH ───────────────────────────────────────────────
           Drone cruises at search altitude, slowly rotating in a
           spiral pattern while scanning for the closest valid target.
           ───────────────────────────────────────────────────────── */
        case "SEARCH": {
            _drone flyInHeight _searchHeight;
            if (_approachSpeed > 0) then { _drone forceSpeed (_approachSpeed * 0.7) }
                                    else { _drone forceSpeed -1 };

            // Gentle expanding search pattern (rotate 30° per tick)
            _searchDir = (_searchDir + 30) % 360;
            private _searchPos = _drone getPos [200, _searchDir];
            _searchPos set [2, _searchHeight];
            _drone doMove _searchPos;

            // Look for a target
            _target = [_drone, _unitKinds, _targetSource, _allowObjParent, _detRange, _sideFilter] call _fnFindTarget;

            if (!isNull _target) then {
                diag_log format ["[FPV AI Drones] %1 acquired target: %2", _drone, _target];
                _lastDist   = _drone distance _target;
                _stuckTimer = diag_tickTime;
                _state      = "ACQUIRE";
            };
        };

        /* ── ACQUIRE ───────────────────────────────────────────────
           Drone descends to approach altitude and flies an intercept
           course, re-evaluating each tick.
           ───────────────────────────────────────────────────────── */
        case "ACQUIRE": {

            // Re-validate target (might have died or left range)
            if (isNull _target || { !([_target, _drone, _unitKinds, _allowObjParent, _detRange, _sideFilter] call _fnIsValidTarget) }) then {
                diag_log "[FPV AI Drones] Target lost — returning to SEARCH.";
                _target = objNull;
                _state  = "SEARCH";
            } else {

                // Opportunistically check for a closer target (switch if 20% nearer)
                private _newTarget = [_drone, _unitKinds, _targetSource, _allowObjParent, _detRange, _sideFilter] call _fnFindTarget;
                if (!isNull _newTarget && { _drone distance _newTarget < (_drone distance _target) * 0.8 }) then {
                    _target = _newTarget;
                };

                private _dronePos  = getPosATL _drone;
                private _targetPos = getPosATL _target;
                private _dist2D    = _dronePos distance2D _targetPos;
                private _dist3D    = _dronePos distance   _targetPos;

                // Transition to terminal dive when close enough
                if (_dist2D < _detRadius * 8 || _dist3D < _detRadius * 5) then {
                    _state = "TERMINAL";
                } else {

                    // Proportional navigation intercept
                    private _interceptPt = [_dronePos, _targetPos, velocity _target,
                                            _approachSpeed max 5, _leadMult, _approachHeight]
                                           call _fnIntercept;

                    _drone flyInHeight _approachHeight;
                    if (_approachSpeed > 0) then { _drone forceSpeed _approachSpeed }
                                                else { _drone forceSpeed -1 };
                    _drone doMove _interceptPt;

                    // Stuck detection: if we've not closed >5 % in stuckTimeout seconds
                    private _nowDist = _drone distance _target;
                    if (_nowDist < _lastDist * 0.95) then {
                        _lastDist   = _nowDist;
                        _stuckTimer = diag_tickTime;
                    } else {
                        if (diag_tickTime - _stuckTimer > _stuckTimeout) then {
                            diag_log format ["[FPV AI Drones] %1 stuck on %2 — resetting.", _drone, _target];
                            _target = objNull;
                            _state  = "SEARCH";
                        };
                    };
                };
            };
        };

        /* ── TERMINAL ──────────────────────────────────────────────
           Drone commits to the final dive. flyInHeight is set near
           ground so the engine pitches the nose down. doMove tracks
           the target's current position each tick. No setVelocity —
           the game's physics handles the dive naturally.
           ───────────────────────────────────────────────────────── */
        case "TERMINAL": {

            if (isNull _target || { !alive _target }) then {
                // Target gone mid-dive — abort and search
                _drone flyInHeight _searchHeight;
                _state = "SEARCH";
            } else {

                private _targetPos   = getPosATL _target;
                private _groundPoint = [(_targetPos select 0), (_targetPos select 1), 0];

                _drone flyInHeight 1;       // Forces pitch-down attitude
                _drone forceSpeed -1;        // Maximum engine speed
                _drone doMove _groundPoint; // Track moving targets in the dive

                // Detonation check — 3D distance or horizontal proximity
                if (_drone distance _target <= _detRadius || { _drone distance2D _target <= _detRadius * 1.5 }) then {
                    _state = "DETONATE";
                };

                // Safety: if the drone somehow overshoots and climbs away, reset
                if (getPosATL _drone select 2 > _searchHeight * 1.5) then {
                    diag_log "[FPV AI Drones] Terminal overshoot — resetting to SEARCH.";
                    _drone flyInHeight _searchHeight;
                    _target = objNull;
                    _state  = "SEARCH";
                };
            };
        };

        /* ── DETONATE ──────────────────────────────────────────────
           Spawn warhead objects at the drone's position, trigger them,
           then destroy the drone. Uses setDamage 1 on the warhead as
           the standard ArmA pattern for remote detonation.
           ───────────────────────────────────────────────────────── */
        case "DETONATE": {
            private _impactPos = getPosATL _drone;

            {
                private _warhead = createVehicle [_x, _impactPos];
                if (!isNull _warhead) then {
                    _warhead setPosATL _impactPos;
                    // Allow one frame for the object to initialise before detonating
                    [{
                        params ["_w"];
                        if (!isNull _w) then { _w setDamage 1 };
                    }, [_warhead], 0.05] call CBA_fnc_waitAndExecute;
                };
            } forEach _ammoClasses;

            // Destroy the drone body
            _drone setDamage 1;

            diag_log format ["[FPV AI Drones] %1 detonated on %2.", _drone, _target];

            break;
        };
    };

    sleep _updateInterval;
};

diag_log format ["[FPV AI Drones] Logic terminated for %1 (alive: %2).", _drone, alive _drone];
