class_name ModDuel
extends DuelCmds
## Mod hook layer, between the ported engine (DuelCmds) and Duel.
##
## A mod can ship scripts (ModScript, mod.json "scripts") that give its cards effects. ModDuel
## loads the scripts of the active mods (CardTables.mod_scripts) and forwards the engine points
## where effects happen to them: stats (f546470), the main step (f53dbf0), summons (f57a490,
## f57d060, f56e6e0, _o_summon_from_hand), card placement (f405d10) and the End Phase (f576350).
## A card asks for an effect with "effect": "<key>" in cards.json (CardTables.mod_effects); the
## script that lists that key handles it. With no scripts and no mod cards every override calls
## `super` straight away, so a duel without mods behaves exactly as before.
##
## Generic, data-driven: "revive_by" in cards.json lists the original cards (internal ids) that
## may Special Summon the card from the Graveyard (f56ba50). The original filter only lists
## monsters of type < 0x15 and leaves out the special types.
##
## With --mod-trace on the command line (after `--`) scripts can print what they do.

## Vanilla revive cards and the Graveyards their list scans: 1 = own, 2 = both.
const REVIVE_SCOPE := {0x3f0: 2, 0x447: 1, 0x45c: 1, 0x487: 1, 0x488: 1, 0x5f0: 1}

var _trace_on := -1
var _trace_seen := {}
var _scripts: Array = []        # ModScript instances, in load order
var _by_effect := {}            # effect key -> ModScript
var _tick := 0
var _tasks: Array = []          # {"at", "task", "tag"} (see schedule)
var _eot_started := false       # End Phase: on_end_phase already ran for this phase
var _cmd_seen := false           # the running command was already announced to the scripts
var _suppress_responses := false
var suppressed_summons := 0
var dialog_literal := ""
var dialog_amount := {}
var dialog_answered := false
var dialog_answer := -1
var dialog_custom_choices := false
var dialog_choice_enabled: Array[bool] = []
var _pending_effect_choice := {}
var _field_target_choices: Array[Dictionary] = []
var field_target_answered := false
var field_target_answer := -1


func _init(tables: CardTables) -> void:
	super(tables)
	for entry: Dictionary in tables.mod_scripts:
		var script := ModScripts.instantiate(str(entry["path"]))
		if script == null:
			continue
		script.duel = self
		script.m = m
		script.cards = cards
		script.mod_id = str(entry["mod"])
		_scripts.append(script)
		for key in script.effects:
			_by_effect[str(key)] = script
		script.on_setup()


func _trace(text: String) -> void:
	if _trace_on < 0:
		_trace_on = int(OS.get_cmdline_user_args().has("--mod-trace"))
	if _trace_on == 1:
		print("[mod-trace] ", text)


## Only traces when the value of `key` changes, so the log is not flooded.
func _trace_change(key: String, value: Variant, text: String) -> void:
	if _trace_on == 0 or _trace_seen.get(key) == value:
		return
	_trace_seen[key] = value
	_trace(text)


## Effect key of the card with that table index ("" if none).
func _mod_effect(index: int) -> String:
	index &= 0xfff
	if index == 0 or cards.mod_effects.is_empty():
		return ""
	return str(cards.mod_effects.get(f401a70(index), ""))


## The script that implements the effect of the card with that table index (null if none).
func script_for(index: int) -> ModScript:
	if _scripts.is_empty():
		return null
	return _by_effect.get(_mod_effect(index))


## Extend a card's field-action mask through the script that owns its effect key.
func mod_monster_effect_actions(p: int, z: int, index: int, mask: int) -> int:
	var script := script_for(index)
	return script.monster_effect_actions(p & 1, z, index & 0xfff, mask) if script != null else mask


## Dispatch a selected field effect to its owning mod script. Null preserves native behavior.
func mod_activate_monster_effect(p: int, z: int, index: int, action: int) -> Variant:
	var script := script_for(index)
	if script == null:
		return null
	p &= 1
	index &= 0xfff
	if action == 3:
		var choices := script.monster_effect_choices(p, z, index)
		var enabled: Array[bool] = []
		var any_enabled := false
		for choice in choices.size():
			var can_use := script.monster_effect_choice_enabled(p, z, index, choice)
			enabled.append(can_use)
			any_enabled = any_enabled or can_use
		if choices.size() == 1:
			if enabled[0]:
				return script.activate_monster_effect_choice(p, z, index, 0)
			_pending_effect_choice = {"dispatch": false, "choices": [choices[0], "Back"], "enabled": [false, true]}
			ask_choices(script.monster_effect_choice_prompt(p, z, index), [choices[0], "Back"], [false, true])
			return 1
		if choices.size() in [2, 3]:
			if not any_enabled:
				return 1
			_pending_effect_choice = {"script": script, "p": p, "z": z, "index": index, "choices": choices.duplicate(), "enabled": enabled}
			ask_choices(script.monster_effect_choice_prompt(p, z, index), choices, enabled)
			return 1
	return script.activate_monster_effect(p, z, index, action)


func _resolve_effect_choice() -> void:
	if _pending_effect_choice.is_empty() or not dialog_answered or not dialog_open.is_empty() or engine_busy():
		return
	var pending: Dictionary = _pending_effect_choice
	_pending_effect_choice = {}
	var choice := int(dialog_answer)
	dialog_answered = false
	dialog_answer = -1
	dialog_custom_choices = false
	dialog_choice_enabled.clear()
	if not bool(pending.get("dispatch", true)):
		return
	var choices: Array = pending["choices"]
	var enabled: Array = pending.get("enabled", [])
	if choice < 0 or choice >= choices.size() or (not enabled.is_empty() and not enabled[choice]):
		return
	var script: ModScript = pending["script"]
	script.activate_monster_effect_choice(int(pending["p"]), int(pending["z"]), int(pending["index"]), choice)


## FUN_0053a400: selected card-menu action. Custom monster effects get first refusal;
## unhandled actions continue through the original engine path.
func f53a400() -> int:
	var action := (m.u32(0xa13408) >> 2) & 0xf
	var p := m.u8(0xa1340f) & 1
	var loc := m.u8(0xa1340f) >> 1
	var z := m.u8(0xa13410)
	var index := m.u16(0xa13404)
	if action in [3, 4] and loc == 0:
		var handled: Variant = mod_activate_monster_effect(p, z, index, action)
		if handled != null:
			# A mod may replace the native action with its own dialog. Clear the native
			# menu action now, or the engine can dispatch it again after the dialog closes.
			_f_card_action_finish()
			return int(handled)
	return super.f53a400()


## FUN_00570450: extend the generic hand-card action mask for script-backed mod effects.
func f570450(p: int, hand: int, index: int) -> int:
	var mask := super.f570450(p, hand, index)
	var script := script_for(index)
	# Divine-Beast monsters (type 24: the Egyptian God Cards) may be Normal Summoned,
	# but the generic engine menu also offers its ordinary monster Set action (bit 0x10).
	# They cannot be Normal Set. Some native restrictions also clear bit 0x1 before this mod
	# hook runs, so restore the Normal Summon action only if the card's script says it is legal.
	if ((f401a20(index) >> 20) & 0x1f) == 24:
		mask &= ~0x10
		var phase := (m.u8(0xa133f2) >> 1) & 7
		var normal_summon_used := (m.u8(DuelMem.pl(p & 1) + 8) & 0x10) != 0
		if phase in [2, 4] and not normal_summon_used and (mask & 0x1) == 0 and f57a490(p, index) != 0:
			mask |= 0x1
	if script == null:
		return mask
	return script.hand_effect_actions(p & 1, hand, index & 0xfff, mask)


## FUN_005712B0: extend the action mask for a face-up field card under the cursor.
func f5712b0() -> int:
	var mask := super.f5712b0()
	var p := m.u32(0xa161a4) & 1
	var loc := m.u32(0xa161a8)
	var zone := m.u32(0xa161ac)
	if loc != 0 or zone >= 5:
		return mask
	var card_index := m.u16(DuelMem.zone(p, zone)) & 0xfff
	if card_index == 0 or (m.u8(DuelMem.zone(p, zone) + 6) & 2) == 0:
		return mask
	return mod_monster_effect_actions(p, zone, card_index, mask)


## FUN_0053bc40: add script-backed monster effects to the response/action mask.
func f53bc40(effect: int, p: int, loc: int, index: int) -> int:
	var mask := super.f53bc40(effect, p, loc, index)
	if loc != 0 or index >= 5:
		return mask
	var card_index := m.u16(DuelMem.zone(p & 1, index) ) & 0xfff
	return mod_monster_effect_actions(p, index, card_index, mask)


# --- helpers for scripts ----------------------------------------------------------------------

## Key of the current placement of the monster in zone z of p (the u16 stamp at +4 changes with
## every placement, so a new monster in the same zone is another key).
func place_key(p: int, z: int) -> int:
	return ((p & 1) << 24) | (z << 16) | m.u16(DuelMem.zone(p & 1, z) + 4)


## The engine is busy: a summon is running or commands are queued.
func engine_busy() -> bool:
	return (m.u8(0xa15bee) & 1) != 0 or m.u16(DuelMem.QUEUE_COUNT) != 0


## Runs `task` after `delay` engine ticks. If it returns false it runs again 5 ticks later.
## While a task with a given tag is pending, has_pending(tag) is true; tag "end_phase" also holds
## the End Phase back until it finishes.
func schedule(delay: int, task: Callable, tag := "") -> void:
	_tasks.append({"at": _tick + delay, "task": task, "tag": tag})


func has_pending(tag := "") -> bool:
	for item: Dictionary in _tasks:
		if tag == "" or item["tag"] == tag:
			return true
	return false


func _run_tasks() -> void:
	var i := 0
	while i < _tasks.size():
		var item: Dictionary = _tasks[i]
		if item["at"] > _tick:
			i += 1
			continue
		if item["task"].call() == false:
			item["at"] = _tick + 5
			i += 1
			continue
		_tasks.remove_at(i)


## Opens a Yes/No dialog using literal mod-provided text.
func ask_literal(text: String, state := 0) -> void:
	f5417e0(0)
	f540d60(1, 0)
	m.set_u16(0xa13406, 0)
	m.set_u8(0xa1340d, state)
	_dialog_literal = text
	dialog_amount.clear()
	dialog_answered = false
	dialog_answer = -1
	dialog_custom_choices = false
	dialog_choice_enabled.clear()


## Open the game's original one-button OK dialog with literal text.
func ask_ok(text: String) -> void:
	f5417e0(0)
	f540d60(0, 0)
	m.set_u16(0xa13406, 0)
	m.set_u8(0xa1340d, 0)
	_dialog_literal = text
	dialog_amount.clear()
	dialog_answered = false
	dialog_answer = -1
	dialog_custom_choices = false
	dialog_choice_enabled.clear()


## Use the original duel popup with an amount slider and its native Yes/No buttons.
func ask_amount(text: String, maximum: int, initial: int, step := 1, state := 0) -> void:
	ask_literal(text, state)
	dialog_amount = {"min": mini(100, maximum), "max": maximum, "value": clampi(initial, mini(100, maximum), maximum), "step": maxi(1, step)}


## Open the game's native two-choice popup using its option textures and keyboard behavior.
func ask_choices(prompt: String, choices: Array[String], enabled: Array[bool] = []) -> void:
	if choices.size() < 2 or choices.size() > 3:
		return
	f5417e0(0)
	f540d60(choices.size(), -1)
	_dialog_literal = prompt + "\n" + "\n".join(choices)
	dialog_amount.clear()
	dialog_answered = false
	dialog_answer = -1
	dialog_custom_choices = true
	dialog_choice_enabled.clear()
	for can_use in enabled:
		dialog_choice_enabled.append(can_use)
	while dialog_choice_enabled.size() < choices.size():
		dialog_choice_enabled.append(true)


## Suspend normal input while the player chooses one of the supplied field placements.
func ask_field_target(choices: Array[Dictionary]) -> void:
	_field_target_choices.clear()
	for choice: Dictionary in choices:
		_field_target_choices.append(choice.duplicate(true))
	field_target_answered = false
	field_target_answer = -1


func field_targeting() -> bool:
	return not _field_target_choices.is_empty()


## A choice is {p, z}: a monster zone (loc 0), or with "loc": 11 the hand position z of player p.
func field_targetable(p: int, loc: int, index: int) -> bool:
	for candidate: Dictionary in _field_target_choices:
		if int(candidate.get("loc", 0)) == loc and int(candidate.get("p", -1)) == (p & 1) and int(candidate.get("z", -1)) == index:
			return true
	return false


func _resolve_field_target_input() -> void:
	if _field_target_choices.is_empty() or (m.u32(0xa114a8) & 0x200) == 0:
		return
	var p := m.u32(0xa161a4) & 1
	var loc := m.u32(0xa161a8)
	var index := m.u32(0xa161ac)
	if ui_hover_object and field_targetable(p, loc, index):
		for i in _field_target_choices.size():
			var candidate: Dictionary = _field_target_choices[i]
			if int(candidate.get("loc", 0)) == loc and int(candidate["p"]) == p and int(candidate["z"]) == index:
				field_target_answer = i
				field_target_answered = true
				break
	if field_target_answered:
		_field_target_choices.clear()
	m.set_u32(0xa114a8, 0)
	ui_mouse_click = false


# --- events: every engine command is announced to the scripts -------------------------------------

func _emit_command(after: bool) -> void:
	var op := cmd_op() & 0xfff
	var name := ModEvents.name_of(op)
	var event := ModEvents.build(op, cmd_player(), cmd_a(), cmd_b(), cmd_c())
	for script: ModScript in _scripts:
		script.on_event(name, event, after)
	# A monster Normal Summoned face-up from the hand (0xc4 finished and it is face-up, not Set).
	if after and op == 0xc4:
		var z := cmd_b() & 0xf
		var summoned := m.u16(DuelMem.zone(cmd_player() & 1, z)) & 0xfff if z < 5 else 0
		if summoned != 0 and (m.u8(DuelMem.zone(cmd_player() & 1, z) + 6) & 2) != 0:
			for script: ModScript in _scripts:
				script.on_normal_summoned(cmd_player() & 1, z, summoned)


## FUN_0053aca0: command dispatcher. The first tick of a command announces it (before).
func dispatch() -> void:
	if not _scripts.is_empty() and not _cmd_seen:
		_cmd_seen = true
		_emit_command(false)
	super.dispatch()


## The command finished: announce it (after).
func finish() -> void:
	if _cmd_seen:
		_cmd_seen = false
		_emit_command(true)
	super.finish()


# --- engine points forwarded to scripts ----------------------------------------------------------

## FUN_00546470: effective monster of zone z of p.
func f546470(p: int, z: int, out: int) -> int:
	var result := super.f546470(p, z, out)
	if _scripts.is_empty() or z >= 5:
		return result
	var index := m.u16(out) & 0xfff
	if index == 0 or (m.u8(DuelMem.zone(p & 1, z) + 6) & 2) == 0:
		return result   # face-down: the original leaves the base values
	for script: ModScript in _scripts:
		script.on_stats(p & 1, z, index, out)
	return result


## FUN_0053dbf0: main engine step (once per native tick).
func f53dbf0() -> int:
	if _scripts.is_empty():
		return super.f53dbf0()
	if field_targeting():
		_tick += 1
		_resolve_field_target_input()
		for script: ModScript in _scripts:
			script.on_tick()
		_run_tasks()
		return 0
	var result := super.f53dbf0()
	_tick += 1
	_resolve_effect_choice()
	for script: ModScript in _scripts:
		script._poll_yes_no()
		script.on_tick()
	_run_tasks()
	return result


## FUN_0057a490: can the card idx be summoned from the hand?
func f57a490(p: int, idx: int) -> int:
	var script := script_for(idx)
	if script != null:
		var answer: Variant = script.can_summon_from_hand(p, idx)
		if answer != null:
			return int(answer)
	return super.f57a490(p, idx)


## FUN_0057d060 (the CPU, player 1): are there tributes to summon the card idx?
func f57d060(idx: int) -> int:
	var script := script_for(idx)
	if script != null:
		var answer: Variant = script.cpu_can_summon(idx)
		if answer != null:
			return int(answer)
	return super.f57d060(idx)


## FUN_0056e6e0: human summon from the hand.
func f56e6e0(mode: int, alternate: int) -> int:
	var script := script_for(m.u16(0xa13404))
	if script != null:
		var answer: Variant = script.human_summon(mode, alternate)
		if answer != null:
			return int(answer)
	return super.f56e6e0(mode, alternate)


## The CPU summon emission (0 = no option, 1 = summoned, 2 = flipped a tribute).
func _o_summon_from_hand(player: int, hand: int, fallback: int, immediate: bool, defensive: bool) -> int:
	var index := m.u16(0xa11fb8 + player * 0xd54 + hand * 4) & 0xfff
	var script := script_for(index)
	if script != null and not immediate:
		var answer: Variant = script.cpu_summon(player, hand, fallback, immediate, defensive)
		if answer != null:
			return int(answer)
	return super._o_summon_from_hand(player, hand, fallback, immediate, defensive)


## 0x71 FUN_00405d10: summon of a card into a zone. Step 4 places it and finishes.
func f405d10() -> int:
	if _scripts.is_empty():
		return super.f405d10()
	var placing := step() == 4
	var p := cmd_player()
	var dst := cmd_a() >> 12
	var index := f401ad0(cmd_b() & 0xfff) & 0xfff
	var result := super.f405d10()
	if placing:
		for script: ModScript in _scripts:
			script.on_placed(p, dst, index)
	return result


## FUN_00576350: End Phase. After the phase announcement (state 0) and before the original's
## end-of-turn effects, scripts get on_end_phase once; the phase waits for tasks tagged
## "end_phase".
func f576350() -> int:
	if _scripts.is_empty():
		return super.f576350()
	if m.u8(0xa133fc) == 0:
		_eot_started = false
		return super.f576350()
	if not _eot_started:
		_eot_started = true
		for script: ModScript in _scripts:
			script.on_end_phase()
	if has_pending("end_phase"):
		return 0
	return super.f576350()


## Skip summon-negation/reaction effects only while a marked mod card is being summoned.
func f57a7c0(reason: int) -> int:
	if _scripts.is_empty():
		return super.f57a7c0(reason)
	var desc := m.u32(0xa15be0)
	var index := m.u32(0xa1195c + (desc & 1) * PS + ((desc >> 1) & 31) * 0x94) & 0xfff
	var script := script_for(index)
	if script == null or not script.blocks_responses(index):
		return super.f57a7c0(reason)
	_suppress_responses = true
	var result := super.f57a7c0(reason)
	_suppress_responses = false
	suppressed_summons += 1
	return result


func f5535a0(e: int, unused: int, hand: int) -> int:
	return 0 if _suppress_responses else super.f5535a0(e, unused, hand)


func f5533d0(e: int, other: int, hand: int) -> int:
	return 0 if _suppress_responses else super.f5533d0(e, other, hand)


# --- rules: the engine asks, scripts answer ---------------------------------------------------------

## False if any script forbids `rule` (a ModScript.rule_* method) for the monster in zone z of p.
func _rule_allows(rule: String, p: int, z: int) -> bool:
	var index := m.u16(DuelMem.zone(p & 1, z)) & 0xfff
	if index == 0:
		return true
	for script: ModScript in _scripts:
		if script.call(rule, p & 1, z, index) == false:
			return false
	return true


## FUN_00571810: can the monster attack.
func f571810(p: int, z: int, a3: int) -> int:
	var result := super.f571810(p, z, a3)
	if result != 0 and not _scripts.is_empty() and not _rule_allows("rule_can_attack", p, z):
		return 0
	return result


## FUN_00544100: can the monster change position.
func f544100(p: int, z: int) -> int:
	var result := super.f544100(p, z)
	if result != 0 and not _scripts.is_empty() and not _rule_allows("rule_can_change_position", p, z):
		return 0
	return result


## FUN_00544210: can the card be a Tribute.
func f544210(p: int, z: int) -> int:
	var result := super.f544210(p, z)
	if result != 0 and not _scripts.is_empty() and not _rule_allows("rule_can_be_tribute", p, z):
		return 0
	return result


# --- revive cards ---------------------------------------------------------------------------------

func _grave_has_revivable(cid: int, scope: int, p: int) -> bool:
	for pl in ([p & 1] if scope == 1 else [0, 1]):
		var q: int = pl * PS
		for i in m.u8(0xa11948 + q):
			var id := f401a70(m.u16(0xa12238 + q + i * 4) & 0xfff)
			if (cards.mod_revive.get(id, []) as Array).has(cid):
				return true
	return false


var _gate_serial := 0
var _gate_active := false


## Describes a chain entry for scripts (see ModScript.on_effect_resolving). The targets are the ones
## the effect stored when they were chosen (FUN_00564e40: count at +10, (z << 8) | p words from +12).
func _chain_info(entry: int) -> Dictionary:
	var flags := m.u16(entry + 2)
	var index := m.u16(entry) & 0xfff
	var targets: Array = []
	for i in mini(m.u8(entry + 10) & 7, 3):
		var packed := m.u16(entry + 12 + i * 2)
		targets.append({"p": packed & 0xff, "z": packed >> 8})
	return {"entry": entry, "serial": _gate_serial, "index": index, "kind": ctype(index),
			"controller": flags & 1, "negated": (m.u8(entry + 4) & 4) != 0, "targets": targets}


## True while a script holds back the resolution of the link at `entry`.
func _chain_gate(entry: int) -> bool:
	if _scripts.is_empty():
		return false
	var info := _chain_info(entry)
	var wait := false
	for script: ModScript in _scripts:
		if script.on_effect_resolving(info):
			wait = true
	return wait


## FUN_0053ca00: before each link resolves (state 4), scripts may react to it (ask, pay, negate).
func f53ca00() -> int:
	var state := (m.u32(0xa15fd0) >> 1) & 0x7f
	if state != 4:
		_gate_active = false
		return super.f53ca00()
	if not _gate_active:
		_gate_active = true
		_gate_serial += 1
	if _chain_gate(0xa15e6c + m.u16(0xa15fc0) * 0x14):
		return 1
	return super.f53ca00()


## Fusion monsters added by a mod (cards.json "fusion_materials"): materials of the recipe, or [].
func _mod_recipe(index: int) -> Array:
	return cards.mod_fusions.get(f401a70(index) & 0xffff, [])


func mod_fusion_count(id: int) -> int:
	return (cards.mod_fusions.get(id & 0xffff, []) as Array).size()


## Exact material search for mod recipes: like FUN_00563c20 but without the substitute fallback
## (a mod Fusion Summon can name "only these materials"). Monsters first, then the hand.
func _fusion_find(p: int, card_id: int, ex1: int, ex2: int) -> int:
	var q := (p & 1) * PS
	for z in 5:
		var ix := m.u16(0xa1195c + q + z * 0x94) & 0xfff
		if ix != 0 and _same_card_id(f401a70(ix), card_id) and (z + 0x4000) != ex1 and (z + 0x4000) != ex2:
			return z + 0x4000
	var i := 0
	while i < m.u8(0xa11946 + q):
		var ix := m.u16(0xa11fb8 + q + i * 4) & 0xfff
		if _same_card_id(f401a70(ix), card_id) and (i + 0x8000) != ex1 and (i + 0x8000) != ex2:
			return i + 0x8000
		i += 1
	return 0xffff


func _same_card_id(a: int, b: int) -> bool:
	a &= 0xffff
	return a == (b & 0xffff) or a == (b & 0xffff) + 0x7d0


## FUN_00563e50 for mod Fusion monsters; the original tables for every other card. Material codes
## go to out_addr in the engine's order (the first recipe material in the highest slot).
func f563e50(p: int, index: int, out_addr: int) -> int:
	var recipe := _mod_recipe(index)
	if recipe.is_empty():
		return super.f563e50(p, index, out_addr)
	if ctype(index) >= 0x15 or (f541950(index) & 0xffff) != 2:
		return 0
	var n := recipe.size()
	var found: Array = []
	for k in n:
		var code := _fusion_find(p, int(recipe[k]), found[0] if found.size() > 0 else 0xffff, found[1] if found.size() > 1 else 0xffff)
		if code == 0xffff:
			return 0
		found.append(code)
		m.set_u16(out_addr + (n - 1 - k) * 2, code)
	for code: int in found:
		if (code & 0x8000) == 0:
			return 1   # a material is on the field: a zone will be free
	return 0 if f543360(p) < 0 else 1


## FUN_00563b70 for mod Fusion monsters: only the recipe's materials, no substitutes.
func f563b70(a: int, b: int) -> int:
	var recipe := _mod_recipe(a)
	if recipe.is_empty():
		return super.f563b70(a, b)
	for mid: int in recipe:
		if _same_card_id(f401a70(b), mid):
			return 1
	return 0


## FUN_0056ba50: list of cards an effect can pick. The revive cards only list monsters of type
## < 0x15, which leaves out mod monsters of a special type. A mod card that names this card in
## "revive_by" is added in Graveyard order, with the same final filters as the original.
func f56ba50(p: int, card_id: int, a3: int) -> int:
	var count := super.f56ba50(p, card_id, a3)
	if cards.mod_revive.is_empty():
		return count
	var cid := card_id & 0xffff
	var scope: int = REVIVE_SCOPE.get(cid, 0)
	if scope == 0 or not _grave_has_revivable(cid, scope, p):
		return count
	var kept: Array = []
	for k in count:
		kept.append(m.u32(E_LIST + k * 4))
	m.set_u16(E_COUNT, 0)
	var filtered := f542fb0(p) == 0
	for pl in ([p & 1] if scope == 1 else [0, 1]):
		var pq: int = pl * PS
		for gi in m.u8(0xa11948 + pq):
			var at := 0xa12238 + pq + gi * 4
			var entry := m.u32(at)
			var ix := entry & 0xfff
			var pos := kept.find(entry)
			if pos >= 0:
				kept.remove_at(pos)
				_e_add(at, 4)
				continue
			var id := f401a70(ix)
			if not (cards.mod_revive.get(id, []) as Array).has(cid):
				continue
			if f56b9e0(pl, gi) == 0 or (entry & 0x20000) != 0 or f583e00(ix) != 0:
				continue
			if filtered and f541ce0(id) != 0:
				continue
			_e_add(at, 4)
	_trace("revive 0x%x: the list offers %d cards (with mod monsters from the Graveyard)" % [cid, m.u16(E_COUNT)])
	return m.u16(E_COUNT)


## The second mod field-action id of a script-backed card is dispatched as Activate and uses the
## native Activate cursor.
func f540b90(action: int) -> int:
	if action == 4:
		var p := m.u32(0xa161a4) & 1
		var loc := m.u32(0xa161a8)
		var z := m.u32(0xa161ac)
		if loc == 0 and z < 5:
			var index := m.u16(DuelMem.zone(p, z)) & 0xfff
			if script_for(index) != null:
				return super.f540b90(3)
	return super.f540b90(action)
