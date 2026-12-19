/*
 * FPV AI Drones - config.cpp
 * ============================================================
 * Defines three Eden Editor modules:
 *   FPV_AI_Drones_Module      - generic, fully configurable
 *   FPV_AI_Drones_AT_Module   - anti-tank preset
 *   FPV_AI_Drones_AP_Module   - anti-personnel preset
 *
 * AT and AP modules inherit from the base and only override
 * defaultValue, so new attributes only need to be added once.
 * ============================================================
 */

class CfgPatches {
    class fpv_ai_drones {
        units[]           = {"FPV_AI_Drones_Module", "FPV_AI_Drones_AT_Module", "FPV_AI_Drones_AP_Module"};
        weapons[]         = {};
        magazines[]       = {};
        requiredVersion   = 1.96;
        requiredAddons[]  = {"A3_Modules_F", "CBA_main"};
        author            = "FPV AI Drones";
        version           = "2.0";
    };
};

class CfgFunctions {
    class FPV_AI_Drones {
        class Functions {
            file = "\fpv_ai_drones\functions";
            class initModule {};   // Reads Eden attributes, validates, dispatches
            class droneLogic {};   // State machine for one drone
            class spawnDrone {};   // Creates vehicle+crew, wires up respawn
        };
    };
};

class CfgVehicles {

    class Logic;
    class Module_F : Logic {
        class AttributesBase {
            class Default;
            class Edit;
            class Combo;
            class Checkbox;
            class NumberState;
        };
        class ModuleDescription;
    };

    /* ============================================================
       BASE MODULE
       All attribute definitions live here.
       Presets inherit and only change defaultValue.
       ============================================================ */
    class FPV_AI_Drones_Module : Module_F {
        scope             = 2;
        displayName       = "FPV AI Drones";
        icon              = "\A3\Modules_F_Curator\Data\iconSmoke_ca.paa";
        category          = "Effects";
        function          = "FPV_AI_Drones_fnc_initModule";
        functionPriority  = 1;
        isGlobal          = 1;
        isTriggerActivated = 0;
        isDisposable      = 0;
        is3DEN            = 0;

        class Attributes : AttributesBase {

            /* -- Drone Identity -------------------------------- */
            class DroneType : Edit {
                property    = "FPV_AI_Drones_DroneType";
                displayName = "Drone Class";
                tooltip     = "CfgVehicles class of the drone to spawn. Must be an Air vehicle.\nExamples: B_Crocus_AP | O_UAV_01_F | B_UAV_02_dynamicLoadout_F";
                defaultValue = """B_Crocus_AP""";
            };
            class SpawnCount : Edit {
                property    = "FPV_AI_Drones_SpawnCount";
                displayName = "Number of Drones";
                tooltip     = "How many drones this module manages simultaneously.\nEach drone is independent and respawns on its own timer.";
                typeName    = "NUMBER";
                defaultValue = "1";
            };
            class RespawnDelay : Edit {
                property    = "FPV_AI_Drones_RespawnDelay";
                displayName = "Respawn Delay (seconds)";
                tooltip     = "Seconds before a destroyed drone is replaced.\nSet to 0 to disable respawning entirely.";
                typeName    = "NUMBER";
                defaultValue = "15";
            };

            /* -- Targeting ------------------------------------- */
            class UnitKinds : Edit {
                property    = "FPV_AI_Drones_UnitKinds";
                displayName = "Target Types  (comma-separated)";
                tooltip     = "isKindOf class names the drone will pursue. Case-sensitive.\nExamples:\n  Man\n  LandVehicle\n  Tank,APC,Car";
                defaultValue = """LandVehicle,Car,Tank""";
            };
            class TargetSource : Combo {
                property    = "FPV_AI_Drones_TargetSource";
                displayName = "Target Pool";
                tooltip     = "Whether to search allUnits (includes infantry) or vehicles only.";
                defaultValue = """vehicles""";
                class Values {
                    class Vehicles { name = "Vehicles only";                   value = "vehicles"; };
                    class AllUnits { name = "All Units (infantry + vehicles)"; value = "allUnits"; };
                };
            };
            class AllowObjectParent : Checkbox {
                property    = "FPV_AI_Drones_AllowObjectParent";
                displayName = "Target Units Inside Vehicles";
                tooltip     = "When enabled, soldiers riding in vehicles can also be targeted.\nRequires Target Pool = All Units and Man in Target Types.";
                defaultValue = "false";
            };
            class TargetDetectionRange : Edit {
                property    = "FPV_AI_Drones_TargetDetectionRange";
                displayName = "Detection Range (metres)";
                tooltip     = "Maximum distance at which the drone will notice and start chasing a target.";
                typeName    = "NUMBER";
                defaultValue = "500";
            };
            class SideFilter : Combo {
                property    = "FPV_AI_Drones_SideFilter";
                displayName = "Whose Side to Attack";
                tooltip     = "'Enemy of drone side' respects normal BIS diplomacy - recommended.\nUse a fixed side to attack specific factions regardless of drone side.";
                defaultValue = """enemy""";
                class Values {
                    class Enemy     { name = "Enemies of drone side (recommended)"; value = "enemy";     };
                    class West      { name = "BLUFOR";                               value = "west";      };
                    class East      { name = "OPFOR";                                value = "east";      };
                    class Guerrilla { name = "Independent";                          value = "guerrilla"; };
                    class Civilian  { name = "Civilian";                             value = "civilian";  };
                };
            };

            /* -- Flight Behaviour ------------------------------ */
            class InitialSearchHeight : Edit {
                property    = "FPV_AI_Drones_InitialSearchHeight";
                displayName = "Search Altitude  (m AGL)";
                tooltip     = "Height above ground the drone cruises at while scanning for targets.\n30-60 m is realistic for FPV scout loitering.";
                typeName    = "NUMBER";
                defaultValue = "50";
            };
            class ApproachHeight : Edit {
                property    = "FPV_AI_Drones_ApproachHeight";
                displayName = "Approach Altitude  (m AGL)";
                tooltip     = "Height during the terminal approach once a target is acquired.\nShould be lower than Search Altitude.";
                typeName    = "NUMBER";
                defaultValue = "15";
            };
            class ApproachSpeed : Edit {
                property    = "FPV_AI_Drones_ApproachSpeed";
                displayName = "Approach Speed  (m/s)";
                tooltip     = "Cruising speed during pursuit. Real racing FPV drones: 25-45 m/s.\nUse -1 to let the engine choose maximum speed.";
                typeName    = "NUMBER";
                defaultValue = "35";
            };
            class LeadMultiplier : Edit {
                property    = "FPV_AI_Drones_LeadMultiplier";
                displayName = "Intercept Lead Multiplier";
                tooltip     = "How far ahead of a moving target the drone aims.\n1.0 = perfectly predicts current velocity. 1.2-1.5 adds margin for error.\nHigh values cause overshooting on fast targets.";
                typeName    = "NUMBER";
                defaultValue = "1.3";
            };

            /* -- Detonation ------------------------------------- */
            class CustomAmmo : Edit {
                property    = "FPV_AI_Drones_CustomAmmo";
                displayName = "Warhead Class(es)  (comma-separated)";
                tooltip     = "CfgAmmo classes spawned at the impact point.\nExamples: SatchelCharge_Remote_Ammo | DemoCharge_Remote_Ammo\nMultiple types separated by commas.";
                defaultValue = """SatchelCharge_Remote_Ammo""";
            };
            class DetonationRadius : Edit {
                property    = "FPV_AI_Drones_DetonationRadius";
                displayName = "Detonation Radius (metres)";
                tooltip     = "3D distance at which the drone detonates.\nSmaller = more precise but may miss moving targets.";
                typeName    = "NUMBER";
                defaultValue = "3";
            };

            /* -- Guidance / Debug ------------------------------- */
            class UpdateInterval : Edit {
                property    = "FPV_AI_Drones_UpdateInterval";
                displayName = "Guidance Update Interval (seconds)";
                tooltip     = "How often the drone re-evaluates its target and flight path.\nLower values = more responsive but higher CPU cost.";
                typeName    = "NUMBER";
                defaultValue = "0.2";
            };
            class StuckTimeout : Edit {
                property    = "FPV_AI_Drones_StuckTimeout";
                displayName = "Stuck Recovery Timeout (seconds)";
                tooltip     = "If the drone has not closed distance on its target within this time,\nthe pursuit is abandoned and it returns to SEARCH.";
                typeName    = "NUMBER";
                defaultValue = "20";
            };
        };

        class ModuleDescription : ModuleDescription {
            description = "FPV AI Kamikaze Drone - Generic variant.\nPursues and detonates on configurable target types.";
            sync[]      = {"All"};
        };
    };

    /* ============================================================
       ANTI-TANK PRESET
       Only override defaultValue entries.
       ============================================================ */
    class FPV_AI_Drones_AT_Module : FPV_AI_Drones_Module {
        scope       = 2;
        displayName = "FPV AI Drones - Anti-Tank";

        class Attributes : AttributesBase {
            class DroneType              : Edit     { property = "FPV_AI_Drones_DroneType";              displayName = "Drone Class";                       tooltip = "CfgVehicles class of the drone."; defaultValue = """B_Crocus_AP"""; };
            class SpawnCount             : Edit     { property = "FPV_AI_Drones_SpawnCount";               displayName = "Number of Drones";                  typeName = "NUMBER"; defaultValue = "1"; };
            class RespawnDelay           : Edit     { property = "FPV_AI_Drones_RespawnDelay";              displayName = "Respawn Delay (seconds);";          typeName = "NUMBER"; defaultValue = "15"; };
            class UnitKinds               : Edit     { property = "FPV_AI_Drones_UnitKinds";                 displayName = "Target Types (comma-separated)";    tooltip = "AT preset targets armoured vehicles."; defaultValue = """Tank,APC,Car,LandVehicle"""; };
            class TargetSource             : Combo  { property = "FPV_AI_Drones_TargetSource";               displayName = "Target Pool";                       defaultValue = """vehicles""";  class Values { class V { name="Vehicles only"; value="vehicles"; }; class A { name="All Units"; value="allUnits"; }; }; };
            class AllowObjectParent        : Checkbox{ property = "FPV_AI_Drones_AllowObjectParent";          displayName = "Target Units Inside Vehicles";     defaultValue = "true"; };
            class TargetDetectionRange    : Edit     { property = "FPV_AI_Drones_TargetDetectionRange";       displayName = "Detection Range (metres);";         typeName = "NUMBER"; defaultValue = "600"; };
            class SideFilter               : Combo  { property = "FPV_AI_Drones_SideFilter";                 displayName = "Whose Side to Attack";              defaultValue = """enemy""";    class Values { class E { name="Enemies of drone side"; value="enemy"; }; class W { name="BLUFOR"; value="west"; }; class O { name="OPFOR"; value="east"; }; }; };
            class InitialSearchHeight     : Edit     { property = "FPV_AI_Drones_InitialSearchHeight";        displayName = "Search Altitude (m AGL);";          typeName = "NUMBER"; defaultValue = "30"; };
            class ApproachHeight           : Edit    { property = "FPV_AI_Drones_ApproachHeight";              displayName = "Approach Altitude (m AGL);";       typeName = "NUMBER"; defaultValue = "10"; };
            class ApproachSpeed             : Edit   { property = "FPV_AI_Drones_ApproachSpeed";               displayName = "Approach Speed  (m/s);";           typeName = "NUMBER"; defaultValue = "40"; };
            class LeadMultiplier            : Edit   { property = "FPV_AI_Drones_LeadMultiplier";              displayName = "Intercept Lead Multiplier;";       typeName = "NUMBER"; defaultValue = "1.4"; };
            class CustomAmmo                : Edit    { property = "FPV_AI_Drones_CustomAmmo";                  displayName = "Warhead Class(es);";               tooltip = "Comma-separated CfgAmmo classes."; defaultValue = """SatchelCharge_Remote_Ammo"""; };
            class DetonationRadius          : Edit   { property = "FPV_AI_Drones_DetonationRadius";             displayName = "Detonation Radius (metres);";     typeName = "NUMBER"; defaultValue = "3"; };
            class UpdateInterval             : Edit  { property = "FPV_AI_Drones_UpdateInterval";               displayName = "Guidance Update Interval (s);";   typeName = "NUMBER"; defaultValue = "0.15"; };
            class StuckTimeout               : Edit  { property = "FPV_AI_Drones_StuckTimeout";                 displayName = "Stuck Recovery Timeout (s);";     typeName = "NUMBER"; defaultValue = "25"; };
        };

        class ModuleDescription : FPV_AI_Drones_Module::ModuleDescription {
            description = "FPV AI Drones - Anti-Tank preset.\nTargets armoured vehicles with satchel charges.\nHigher detection range, lower approach altitude for a fast nose-down dive.";
            sync[]      = {"All"};
        };
    };

    /* ============================================================
       ANTI-PERSONNEL PRESET
       ============================================================ */
    class FPV_AI_Drones_AP_Module : FPV_AI_Drones_Module {
        scope       = 2;
        displayName = "FPV AI Drones - Anti-Personnel";

        class Attributes : AttributesBase {
            class DroneType              : Edit     { property = "FPV_AI_Drones_DroneType";              displayName = "Drone Class";                       tooltip = "CfgVehicles class of the drone."; defaultValue = """B_Crocus_AP"""; };
            class SpawnCount             : Edit     { property = "FPV_AI_Drones_SpawnCount";               displayName = "Number of Drones";                  typeName = "NUMBER"; defaultValue = "1"; };
            class RespawnDelay           : Edit     { property = "FPV_AI_Drones_RespawnDelay";              displayName = "Respawn Delay (seconds);";          typeName = "NUMBER"; defaultValue = "10"; };
            class UnitKinds               : Edit     { property = "FPV_AI_Drones_UnitKinds";                 displayName = "Target Types (comma-separated)";    tooltip = "AP preset targets infantry."; defaultValue = """Man"""; };
            class TargetSource             : Combo  { property = "FPV_AI_Drones_TargetSource";               displayName = "Target Pool";                       defaultValue = """allUnits""";  class Values { class A { name="All Units"; value="allUnits"; }; class V { name="Vehicles only"; value="vehicles"; }; }; };
            class AllowObjectParent        : Checkbox{ property = "FPV_AI_Drones_AllowObjectParent";          displayName = "Target Units Inside Vehicles";     defaultValue = "false"; };
            class TargetDetectionRange    : Edit     { property = "FPV_AI_Drones_TargetDetectionRange";       displayName = "Detection Range (metres);";         typeName = "NUMBER"; defaultValue = "400"; };
            class SideFilter               : Combo  { property = "FPV_AI_Drones_SideFilter";                 displayName = "Whose Side to Attack";              defaultValue = """enemy""";    class Values { class E { name="Enemies of drone side"; value="enemy"; }; class W { name="BLUFOR"; value="west"; }; class O { name="OPFOR"; value="east"; }; }; };
            class InitialSearchHeight     : Edit     { property = "FPV_AI_Drones_InitialSearchHeight";        displayName = "Search Altitude (m AGL);";          typeName = "NUMBER"; defaultValue = "50"; };
            class ApproachHeight           : Edit    { property = "FPV_AI_Drones_ApproachHeight";              displayName = "Approach Altitude (m AGL);";       typeName = "NUMBER"; defaultValue = "20"; };
            class ApproachSpeed             : Edit   { property = "FPV_AI_Drones_ApproachSpeed";               displayName = "Approach Speed  (m/s);";           typeName = "NUMBER"; defaultValue = "30"; };
            class LeadMultiplier            : Edit   { property = "FPV_AI_Drones_LeadMultiplier";              displayName = "Intercept Lead Multiplier;";       typeName = "NUMBER"; defaultValue = "1.2"; };
            class CustomAmmo                : Edit    { property = "FPV_AI_Drones_CustomAmmo";                  displayName = "Warhead Class(es);";               tooltip = "Comma-separated CfgAmmo classes."; defaultValue = """DemoCharge_Remote_Ammo"""; };
            class DetonationRadius          : Edit   { property = "FPV_AI_Drones_DetonationRadius";             displayName = "Detonation Radius (metres);";     typeName = "NUMBER"; defaultValue = "2"; };
            class UpdateInterval             : Edit  { property = "FPV_AI_Drones_UpdateInterval";               displayName = "Guidance Update Interval (s);";   typeName = "NUMBER"; defaultValue = "0.2"; };
            class StuckTimeout               : Edit  { property = "FPV_AI_Drones_StuckTimeout";                 displayName = "Stuck Recovery Timeout (s);";     typeName = "NUMBER"; defaultValue = "15"; };
        };

        class ModuleDescription : FPV_AI_Drones_Module::ModuleDescription {
            description = "FPV AI Drones - Anti-Personnel preset.\nTargets infantry with demo charges.\nModerate detection range, higher search altitude for area coverage.";
            sync[]      = {"All"};
        };
    };
};
