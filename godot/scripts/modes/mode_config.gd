class_name ModeConfig
extends Resource
## Data-driven configuration for a play mode (arcade / boss_rush / survival /
## training). Pure data + preset factories; no simulation or render logic.
##
## The mode layer CONFIGURES the fight scene through `RunState.fight_config()`;
## it never touches fight internals (see godot/docs/MODES.md for the seams).

const MODE_IDS: Array[String] = ["arcade", "boss_rush", "survival", "training"]

## Meter carry rules between fights: "none" | "percent" | "full"
const METER_NONE := "none"
const METER_PERCENT := "percent"
const METER_FULL := "full"

@export var mode_id: String = "arcade"
## Ladder length. 0 = derived from the ladder builder; survival is endless
## (Ladder.total() reports 0 and the UI shows escalating depth instead).
@export var ladder_length: int = 0
## Difficulty is a float AI level; ramp is added per fight index.
@export var difficulty_start: float = 0.55
@export var difficulty_ramp: float = 0.06
@export var difficulty_max: float = 1.35
## Survival escalates in blocks of 5 fights instead of linearly.
@export var survival_escalation_step: float = 0.12

## Percent of max health restored between fights (applied to carried health).
@export var health_restore_percent: float = 40.0

## Meter carry rule + fraction used when rule == "percent".
@export var meter_carry_rule: String = METER_PERCENT
@export var meter_carryover_percent: float = 50.0

## Lives per run (survival/arcade lose a life on a defeat; 0 = endless retries
## is NOT allowed — training ignores lives entirely).
@export var lives: int = 3

## Deterministic scoring knobs (Scoring reads these).
@export var win_score: int = 1000
@export var perfect_win_bonus: int = 500
@export var time_bonus_max: int = 500
@export var no_ultimate_bonus: int = 250
@export var combo_bonus_per_hit: int = 10
## Fight clock used for the time bonus, in seconds (sim ticks = seconds * 60).
@export var time_limit_seconds: int = 99


static func make(p_mode_id: String) -> ModeConfig:
	var cfg := ModeConfig.new()
	cfg.mode_id = p_mode_id
	match p_mode_id:
		"arcade":
			cfg.ladder_length = 25
			cfg.difficulty_start = 0.55
			cfg.difficulty_ramp = 0.06
			cfg.difficulty_max = 1.35
			cfg.health_restore_percent = 40.0
			cfg.meter_carry_rule = METER_PERCENT
			cfg.meter_carryover_percent = 50.0
			cfg.lives = 3
		"boss_rush":
			cfg.ladder_length = 25
			cfg.difficulty_start = 0.50
			cfg.difficulty_ramp = 0.04
			cfg.difficulty_max = 1.50
			cfg.health_restore_percent = 25.0
			cfg.meter_carry_rule = METER_PERCENT
			cfg.meter_carryover_percent = 35.0
			cfg.lives = 2
		"survival":
			cfg.ladder_length = 0 # endless
			cfg.difficulty_start = 0.60
			cfg.difficulty_max = 2.00
			cfg.health_restore_percent = 15.0
			cfg.meter_carry_rule = METER_PERCENT
			cfg.meter_carryover_percent = 50.0
			cfg.lives = 1
		"training":
			cfg.ladder_length = 1
			cfg.difficulty_start = 0.5
			cfg.difficulty_ramp = 0.0
			cfg.health_restore_percent = 100.0
			cfg.meter_carry_rule = METER_FULL
			cfg.lives = 0
		_:
			push_warning("ModeConfig.make: unknown mode '%s', using arcade" % p_mode_id)
			return make("arcade")
	return cfg


func is_endless() -> bool:
	return mode_id == "survival" or ladder_length <= 0
