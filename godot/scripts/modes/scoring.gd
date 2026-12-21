class_name Scoring
extends RefCounted
## Deterministic score rules for mode runs. All inputs come from the fight
## result Dictionary (documented seam) — no clocks, no RNG, no render state.
##
## Fight result contract (produced by the fight scene / results screen):
##   {
##     "won": bool,
##     "health_pct": float,        # player health remaining, 0..100
##     "elapsed_ticks": int,       # sim ticks consumed by the fight
##     "used_ultimate": bool,
##     "max_combo": int,
##   }

const RANK_S := "S"
const RANK_A := "A"
const RANK_B := "B"
const RANK_C := "C"

## Rank thresholds as a fraction of the ideal per-fight score (win + perfect +
## full time bonus + no-ultimate = 2250 by default config).
const RANK_S_FRAC := 0.9
const RANK_A_FRAC := 0.7
const RANK_B_FRAC := 0.5


## Score one fight. Returns a breakdown Dictionary:
## { total, win, perfect, time_bonus, no_ultimate, combo_bonus, rank }
static func fight_score(cfg: ModeConfig, result: Dictionary) -> Dictionary:
	var win_score := 0
	var perfect := 0
	var time_bonus := 0
	var no_ult := 0
	var combo := 0
	var rank := RANK_C
	if cfg != null and result.get("won", false):
		win_score = cfg.win_score
		var health_pct := float(result.get("health_pct", 0.0))
		if health_pct >= 99.999:
			perfect = cfg.perfect_win_bonus
		var limit_ticks: int = cfg.time_limit_seconds * 60
		var elapsed := int(result.get("elapsed_ticks", limit_ticks))
		var remaining := clampi(limit_ticks - elapsed, 0, limit_ticks)
		# Time bonus scales linearly with remaining seconds, max at a flash KO.
		time_bonus = int(round(float(cfg.time_bonus_max) * (float(remaining) / float(limit_ticks))))
		if not bool(result.get("used_ultimate", false)):
			no_ult = cfg.no_ultimate_bonus
		combo = maxi(int(result.get("max_combo", 0)), 0) * cfg.combo_bonus_per_hit
		rank = fight_rank(win_score + perfect + time_bonus + no_ult, cfg)
	return {
		"total": win_score + perfect + time_bonus + no_ult + combo,
		"win": win_score,
		"perfect": perfect,
		"time_bonus": time_bonus,
		"no_ultimate": no_ult,
		"combo_bonus": combo,
		"rank": rank,
	}


## Per-fight rank from the fixed bonuses (combo excluded so ranks stay stable
## regardless of combo length).
static func fight_rank(fixed_score: int, cfg: ModeConfig) -> String:
	var ideal := _ideal_per_fight(cfg)
	return _rank_for_fraction(float(fixed_score) / float(ideal))


## Run rank from total score over fights fought.
static func run_rank(total_score: int, fights_fought: int, cfg: ModeConfig) -> String:
	if fights_fought <= 0:
		return RANK_C
	var ideal := _ideal_per_fight(cfg) * fights_fought
	return _rank_for_fraction(float(total_score) / float(ideal))


static func _ideal_per_fight(cfg: ModeConfig) -> int:
	if cfg == null:
		return 2250
	return cfg.win_score + cfg.perfect_win_bonus + cfg.time_bonus_max + cfg.no_ultimate_bonus


static func _rank_for_fraction(frac: float) -> String:
	if frac >= RANK_S_FRAC:
		return RANK_S
	if frac >= RANK_A_FRAC:
		return RANK_A
	if frac >= RANK_B_FRAC:
		return RANK_B
	return RANK_C


## Aggregate Dictionary for the results screen (documented seam).
static func results_summary(cfg: ModeConfig, run: RunState) -> Dictionary:
	var run_score := 0
	var won := 0
	var max_combo := 0
	for r in run.results:
		run_score += int(r.get("total", 0))
		if bool(r.get("won", false)):
			won += 1
		max_combo = maxi(max_combo, int(r.get("combo_hits", 0)))
	var fought := run.results.size()
	return {
		"mode": run.cfg.mode_id if run.cfg != null else "",
		"score": run_score,
		"fights_fought": fought,
		"fights_won": won,
		"max_combo": max_combo,
		"reached_index": run.index,
		"lives_left": run.lives,
		"victory": run.is_victory(),
		"rank": run_rank(run_score, fought, cfg),
	}
