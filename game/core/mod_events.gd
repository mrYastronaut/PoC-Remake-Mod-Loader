class_name ModEvents
extends RefCounted
## Names for the duel engine's commands, so mod scripts can react to what happens in a duel.
##
## Every action in a duel (a draw, a summon, a Life Point change, a turn starting...) runs as a
## numbered command through one dispatcher. ModDuel announces each command to the mod scripts
## twice: before it runs and after it finished (ModScript.on_event). The commands with a known
## meaning have a readable name; any other command is announced as "op_<hex>" (for example
## "op_79"), so a script can listen to every engine command without engine changes.

const NAMES := {
	0x01: "turn_start",       ## p = the player whose turn starts
	0x02: "turn_end",         ## p = the player whose turn ends
	0x42: "lp_gain",          ## amount = Life Points gained by p
	0x43: "lp_loss",          ## amount = Life Points lost by p (costs, damage)
	0x61: "draw",             ## count = cards p draws
	0x71: "summon",           ## zone = monster zone, card_id = card summoned into it
	0x72: "effect_animation", ## a card (a) shows its effect glow
	0x7f: "position_change",  ## a = zone, the monster changes its battle position
	0x80: "flip",             ## a = zone
	0x91: "flip",             ## a = zone
	0xc4: "hand_monster",     ## a monster is summoned or set from the hand: zone, hand, card_id
	0xc5: "hand_spell_trap",  ## a spell/trap is activated or set from the hand
}


static func name_of(op: int) -> String:
	op &= 0xfff
	return NAMES.get(op, "op_%02x" % op)


## The event dictionary a script receives: the raw command registers plus the fields that are
## known for that command.
static func build(op: int, p: int, a: int, b: int, c: int) -> Dictionary:
	op &= 0xfff
	var e := {"op": op, "p": p, "a": a, "b": b, "c": c}
	match op:
		0x42, 0x43:
			e["amount"] = a
		0x61:
			e["count"] = b
		0x71:
			e["zone"] = a >> 12
			e["card_id"] = b & 0xfff
		0xc4:
			e["card_id"] = a & 0xfff
			e["zone"] = b & 0xf
			e["hand"] = (b & 0xff) >> 4
		0x7f, 0x80, 0x91:
			e["zone"] = a
	return e
