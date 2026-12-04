extends RefCounted
class_name Mastery
## Pure rules for skill scores, proficiency gates, XP levels and per-word mastery ranks.
## Implements docs/GAME_DESIGN.md §5 and §6. No node access, no I/O: everything here is
## unit-tested headlessly in tests/test_runner.gd.


## The tracked skills, in dashboard order. Keys are also used in the save file. Writing (書き,
## added 2026-11-19) is optional like listening: it is in no gate, so exams are unchanged.
const SKILLS: Array[StringName] = [&"vocab", &"grammar", &"reading", &"listening", &"conversation", &"kanji", &"writing"]

const SKILL_LABEL_JA := {
	&"vocab": "{語彙|ごい}", &"grammar": "{文法|ぶんぽう}", &"reading": "{読解|どっかい}",
	&"listening": "{聴解|ちょうかい}", &"conversation": "{会話|かいわ}", &"kanji": "{漢字|かんじ}",
	&"writing": "{書|か}き",
}
const SKILL_LABEL_EN := {
	&"vocab": "Vocabulary", &"grammar": "Grammar", &"reading": "Reading",
	&"listening": "Listening", &"conversation": "Conversation", &"kanji": "Kanji",
	&"writing": "Writing",
}

## Stages in order. Content exists for N5 only in Phase 1; later stages are gated but empty.
const STAGES: Array[StringName] = [&"N5", &"N4", &"N3", &"N2", &"N1", &"MASTERY"]
const STAGE_LABEL_JA := {
	&"N5": "N5 {初級|しょきゅう}", &"N4": "N4 {初中級|しょちゅうきゅう}", &"N3": "N3 {中級|ちゅうきゅう}",
	&"N2": "N2 {中上級|ちゅうじょうきゅう}", &"N1": "N1 {上級|じょうきゅう}", &"MASTERY": "{完全習得|かんぜんしゅうとく}",
}

## Gate thresholds (percent) per stage exam (GDD §5.4). Listening is optional until TTS ships
## (Phase 7), so it is absent from the N5 gate.
const GATES := {
	&"N5": {&"vocab": 85, &"grammar": 90, &"reading": 85, &"conversation": 80, &"kanji": 80},
	&"N4": {&"vocab": 85, &"grammar": 90, &"reading": 85, &"listening": 85, &"conversation": 82, &"kanji": 80},
	&"N3": {&"vocab": 85, &"grammar": 88, &"reading": 85, &"listening": 85, &"conversation": 85, &"kanji": 82},
	&"N2": {&"vocab": 85, &"grammar": 88, &"reading": 85, &"listening": 85, &"conversation": 88, &"kanji": 85},
	&"N1": {&"vocab": 85, &"grammar": 88, &"reading": 85, &"listening": 85, &"conversation": 90, &"kanji": 85},
}

## The exam unlocks when every mandatory score is at least threshold - EXAM_MARGIN (GDD §5.4 rule 1).
const EXAM_MARGIN := 15
const EXAM_COOLDOWN_SECONDS := 24 * 3600
const EXAM_PASS_XP := 1000

## Skill score formula (GDD §5.2).
const ALPHA := 0.08
const CONFIDENCE_SAMPLES := 30.0
## Coverage weight per skill: inventory skills blend coverage 50/50 with performance.
## Vocabulary and kanji lean on performance (like reading and conversation) and use coverage of
## part of the stage inventory, so they move at a similar pace (paced 2026-12-02).
const COVERAGE_WEIGHT := {&"vocab": 0.25, &"kanji": 0.25, &"grammar": 0.25, &"reading": 0.0, &"listening": 0.0, &"conversation": 0.0, &"writing": 0.5}
## Share of a stage's words / kanji that counts as full coverage for 語彙 and 漢字. The rest of the
## inventory is still taught; it just is not required to fill the bar.
const COVERAGE_TARGET := 0.5
## Credit a Familiar word (or a kanji seen only in Familiar words) gives toward coverage.
const FAMILIAR_CREDIT := 0.5
## A grammar point counts as covered after this many correct answers.
const GRAMMAR_COVERED_AT := 3
## Assessment samples weigh more than practice samples.
const ASSESSMENT_WEIGHT := 1.5

## Per-word mastery ranks (GDD §6.1).
enum Rank { UNSEEN, DISCOVERED, FAMILIAR, LEARNED, PROFICIENT, MASTERED }
const RANK_LABEL_JA := ["{未知|みち}", "{発見|はっけん}", "{見覚|みおぼ}え", "{学習済|がくしゅうず}み", "{使|つか}える", "{習得|しゅうとく}"]
const RANK_LABEL_EN := ["Unseen", "Discovered", "Familiar", "Learned", "Proficient", "Mastered"]

## Activity -> {skill: weight} (GDD §5.3). Each answer emits one sample per listed skill.
const ACTIVITY_WEIGHTS := {
	&"kana": {&"reading": 0.2},
	&"review_recognition": {&"vocab": 1.0},
	&"review_recognition_kanji": {&"vocab": 1.0, &"kanji": 0.3},
	&"review_recall": {&"vocab": 1.0},
	&"review_kanji_reading": {&"vocab": 0.3, &"kanji": 1.0},
	&"review_example_reading": {&"vocab": 0.3, &"reading": 1.0},
	&"grammar_quiz": {&"grammar": 1.0, &"reading": 0.2},
	&"sentence_builder": {&"vocab": 0.2, &"grammar": 0.6, &"reading": 0.2},
	&"scenario_turn": {&"vocab": 0.2, &"grammar": 0.2, &"conversation": 0.6},
	&"passage": {&"reading": 1.0, &"vocab": 0.2},
	&"listening": {&"listening": 1.0, &"vocab": 0.2},
	&"shadowing": {&"listening": 0.4, &"conversation": 0.3},
	&"anchor_grammar": {&"grammar": 1.0},
	&"anchor_reading": {&"reading": 1.0},
	&"anchor_conversation": {&"conversation": 1.0},
	&"anchor_vocab": {&"vocab": 1.0},
	&"anchor_kanji": {&"kanji": 1.0},
	&"anchor_listening": {&"listening": 1.0},
	# Writing practice (GDD §10.3): tracing teaches the strokes, writing from memory proves them.
	&"kanji_tracing": {&"writing": 0.5},
	&"kanji_writing": {&"writing": 1.0, &"kanji": 0.3},
	# 表現 screen (GDD §9.5): register rewrites and spotting unnatural replies.
	&"rewrite": {&"grammar": 0.6, &"conversation": 0.4},
	&"naturalness": {&"conversation": 0.8, &"grammar": 0.2},
	# Speaking an answer (Android speech recognition), on top of the answer's own sample.
	&"speaking": {&"conversation": 0.5, &"listening": 0.2},
	# A message sent in AIと話す (free conversation practice).
	&"ai_chat": {&"conversation": 0.3},
}

## XP per item (GDD §5.5).
const XP := {&"kana": 2, &"review": 5, &"sentence": 20, &"sentence_hinted": 10, &"scenario_turn": 15,
	&"grammar_quiz": 10, &"scenario_complete": 200, &"daily_assessment": 250, &"listening": 5, &"passage": 10,
	&"kanji_tracing": 5, &"kanji_writing": 15, &"rewrite": 10, &"naturalness": 10}

## Mastered words keep their rank on a single lapse; a second lapse within this window demotes
## them (GDD §13 question 5, resolved 2026-11-12).
const MASTERED_GRACE_SECONDS := 30 * 24 * 3600

## Escalating gate-exam cooldown after consecutive fails (GDD §13 question 6): 24 h, 48 h, 72 h.
const EXAM_COOLDOWNS_H: Array[int] = [24, 48, 72]


static func exam_cooldown_seconds(consecutive_fails: int) -> int:
	return EXAM_COOLDOWNS_H[clampi(consecutive_fails - 1, 0, EXAM_COOLDOWNS_H.size() - 1)] * 3600


# ---------------------------------------------------------------- skill scores

## A fresh per-skill record.
static func new_skill() -> Dictionary:
	return {"perf": 0.0, "n": 0.0}


## Apply one sample: [param c] is correctness in {0, 0.5, 1}, [param w] the sample weight.
## perf <- perf + alpha * w * (c - perf);  n <- n + w
static func apply_sample(skill: Dictionary, c: float, w: float) -> Dictionary:
	var perf := float(skill.get("perf", 0.0))
	var n := float(skill.get("n", 0.0))
	c = clampf(c, 0.0, 1.0)
	return {"perf": clampf(perf + ALPHA * w * (c - perf), 0.0, 1.0), "n": n + w}


## score = round(100 * (covw * cov + (1 - covw) * perf * confidence)), confidence = min(1, n / 30).
static func score(skill: Dictionary, key: StringName, coverage: float) -> int:
	var covw := float(COVERAGE_WEIGHT.get(key, 0.0))
	var perf := float(skill.get("perf", 0.0))
	var confidence := minf(1.0, float(skill.get("n", 0.0)) / CONFIDENCE_SAMPLES)
	return roundi(100.0 * (covw * clampf(coverage, 0.0, 1.0) + (1.0 - covw) * perf * confidence))


## Emit the samples one activity answer produces. Returns {skill: weight} scaled for assessments.
static func samples_for(activity: StringName, from_assessment: bool = false) -> Dictionary:
	var weights: Dictionary = ACTIVITY_WEIGHTS.get(activity, {})
	if not from_assessment:
		return weights
	var scaled := {}
	for skill: StringName in weights:
		scaled[skill] = float(weights[skill]) * ASSESSMENT_WEIGHT
	return scaled


# ---------------------------------------------------------------- gates & stages

## Evaluate the gate for [param stage] against score ints. Returns
## {passed: bool, failing: Array[StringName], required: Dictionary}.
static func evaluate_gate(scores: Dictionary, stage: StringName) -> Dictionary:
	var required: Dictionary = GATES.get(stage, {})
	var failing: Array[StringName] = []
	for skill: StringName in required:
		if int(scores.get(skill, 0)) < int(required[skill]):
			failing.append(skill)
	return {"passed": failing.is_empty(), "failing": failing, "required": required}


## True when every mandatory score is within EXAM_MARGIN of its threshold (GDD §5.4 rule 1).
static func exam_unlocked(scores: Dictionary, stage: StringName) -> bool:
	var required: Dictionary = GATES.get(stage, {})
	for skill: StringName in required:
		if int(scores.get(skill, 0)) < int(required[skill]) - EXAM_MARGIN:
			return false
	return not required.is_empty()


static func next_stage(stage: StringName) -> StringName:
	var i := STAGES.find(stage)
	if i == -1 or i + 1 >= STAGES.size():
		return stage
	return STAGES[i + 1]


## Mandatory skills for a stage sorted by gap (threshold - score), largest first.
static func skills_by_gap(scores: Dictionary, stage: StringName) -> Array[StringName]:
	var required: Dictionary = GATES.get(stage, GATES[&"N5"])
	var keys: Array[StringName] = []
	for skill: StringName in required:
		keys.append(skill)
	keys.sort_custom(func(a: StringName, b: StringName) -> bool:
		var gap_a := int(required[a]) - int(scores.get(a, 0))
		var gap_b := int(required[b]) - int(scores.get(b, 0))
		return gap_a > gap_b)
	return keys


# ---------------------------------------------------------------- XP

## Level L needs 500 * L * (L - 1) cumulative XP: L2 at 1000, L5 at 10000, L10 at 45000.
## Correctness of one written kanji from its stroke mistakes (a mistake = a stroke that needed a
## second try or the hint): clean = 1, a few slips = 0.5, otherwise 0.
static func writing_correctness(mistakes: int, stroke_count: int) -> float:
	if mistakes <= 0:
		return 1.0
	if mistakes <= 1 + stroke_count / 5:
		return 0.5
	return 0.0


## Coverage from credit points (Learned = 1, Familiar = FAMILIAR_CREDIT) over a pool of
## [param size] items, where COVERAGE_TARGET of the pool counts as full.
static func inventory_coverage(credit: float, size: int) -> float:
	if size <= 0:
		return 1.0
	return clampf(credit / (size * COVERAGE_TARGET), 0.0, 1.0)


static func level_for_xp(xp: int) -> int:
	return int(floor((1.0 + sqrt(1.0 + float(xp) / 125.0)) / 2.0))


static func xp_for_level(level: int) -> int:
	return 500 * level * (level - 1)


# ---------------------------------------------------------------- word ranks

## A fresh per-word record (GDD §6.1 / §11.7).
static func new_word() -> Dictionary:
	return {"rank": Rank.UNSEEN, "rec": 0, "rcl": 0, "use": 0, "box": 0, "due": 0, "streak": 0, "lapses": 0}


## The rank a word has earned from its counters, box and streak (GDD §6.1 table). Promotion is
## capped at one rank above [param current] per call.
static func promoted_rank(word: Dictionary) -> int:
	var current := int(word.get("rank", Rank.UNSEEN))
	if current == Rank.UNSEEN:
		return Rank.UNSEEN
	var rec := int(word.get("rec", 0))
	var rcl := int(word.get("rcl", 0))
	var use := int(word.get("use", 0))
	var box := int(word.get("box", 0))
	var streak := int(word.get("streak", 0))
	var earned := Rank.DISCOVERED
	if rec >= 2:
		earned = Rank.FAMILIAR
	if rec >= 3 and rcl >= 2:
		earned = Rank.LEARNED
	if rcl >= 4 and use >= 2 and box >= 4:
		earned = Rank.PROFICIENT
	if use >= 4 and box >= 6 and streak >= 6:
		earned = Rank.MASTERED
	return clampi(earned, current, current + 1)


## Record a correct answer on [param dimension] ("rec", "rcl" or "use"). Returns the new record.
static func word_correct(word: Dictionary, dimension: String) -> Dictionary:
	var out := word.duplicate()
	if int(out["rank"]) == Rank.UNSEEN:
		out["rank"] = Rank.DISCOVERED
	out[dimension] = int(out.get(dimension, 0)) + 1
	out["streak"] = int(out.get("streak", 0)) + 1
	out["rank"] = promoted_rank(out)
	return out


## Record a lapse on [param dimension] (GDD §6.2): streak 0, lapses +1, counter -2 (floor 0),
## box -2 (floor 0), rank -1 if at least Learned. Floor is Familiar.
## Mastered words get one grace lapse per MASTERED_GRACE_SECONDS: counters and box still drop,
## but the rank only falls on a second lapse inside the window.
static func word_lapse(word: Dictionary, dimension: String, now: int = 0) -> Dictionary:
	var out := word.duplicate()
	if int(out["rank"]) == Rank.UNSEEN:
		out["rank"] = Rank.DISCOVERED
	out["streak"] = 0
	out["lapses"] = int(out.get("lapses", 0)) + 1
	out[dimension] = maxi(0, int(out.get(dimension, 0)) - 2)
	out["box"] = maxi(0, int(out.get("box", 0)) - 2)
	var last := int(out.get("last_lapse", 0))
	var graced := int(out["rank"]) == Rank.MASTERED and (last == 0 or now - last > MASTERED_GRACE_SECONDS)
	if int(out["rank"]) >= Rank.LEARNED and not graced:
		out["rank"] = maxi(int(out["rank"]) - 1, Rank.FAMILIAR)
	out["last_lapse"] = now
	return out
