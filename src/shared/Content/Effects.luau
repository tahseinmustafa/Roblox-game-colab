--!strict
-- Effect records shared by focus trees and research trees. Era-agnostic: the allowed unit,
-- building, stat and special names come from the era's Vocabulary (data/<era>/Vocabulary.luau),
-- so this module names no country, unit or date. Design: docs/design/15-national-focus.md.

export type EffectKind =
	"build" -- add buildings: building, amount, at
	| "units" -- free units: unit, amount, size, at
	| "modifier" -- percent change to a stat: stat, amount (+10 = +10%), optional minutes, scope
	| "unlock" -- unlock: "unit:<name>", "template:<name>" or "feature:<name>"
	| "researchSlot" -- amount
	| "general" -- free general: optional trait, optional amount = traits to pick from
	| "generalSkill" -- stat (skill name), amount, scope ("all" or "one")
	| "manpower" -- one-shot percent of pool: amount
	| "warGoal" -- target tag, optional instant
	| "diplomacy" -- action, optional targets (tags)
	| "special" -- a mechanic the engine implements by id: special

export type Effect = {
	kind: EffectKind,
	building: string?,
	unit: string?,
	size: ("brigade" | "division" | "wing" | "ship")?,
	stat: string?,
	scope: string?,
	unlock: string?,
	trait: string?,
	special: string?,
	action: string?,
	target: string?,
	targets: { string }?,
	at: string?,
	amount: number?,
	minutes: number?,
	instant: boolean?,
}

-- Names an era allows in its data. Lists, not sets, so data files stay plain.
export type Vocabulary = {
	parties: { string },
	units: { string },
	buildings: { string },
	stats: { string },
	skills: { string },
	traits: { string },
	features: { string },
	templates: { string },
	regions: { string }, -- fixed keywords; "region:<snake_case>" and "border:<TAG>" are also accepted
	diplomacy: { string },
	specials: { string },
	conditions: { string },
	triggers: { string },
}

local Effects = {}

local NO_STRINGS: { string } = {}

local function has(list: { string }, value: string?): boolean
	if value == nil then
		return false
	end
	return table.find(list, value) ~= nil
end

function Effects.isTag(value: any): boolean
	return type(value) == "string" and string.match(value, "^%u%u%u$") ~= nil
end

function Effects.isRegion(vocab: Vocabulary, value: string?): boolean
	if value == nil then
		return false
	end
	if has(vocab.regions, value) then
		return true
	end
	if string.match(value, "^region:[%l_]+$") then
		return true
	end
	local tag = string.match(value, "^border:(%u%u%u)$")
	return tag ~= nil
end

local function positive(n: number?): boolean
	return type(n) == "number" and n > 0
end

-- Returns a list of problems with one effect; `where` prefixes each message.
function Effects.validate(vocab: Vocabulary, effect: Effect, where: string): { string }
	local errors = {}
	local function fail(msg: string)
		table.insert(errors, `{where}: {msg}`)
	end

	local kind = effect.kind
	if kind == "build" then
		if not has(vocab.buildings, effect.building) then
			fail(`unknown building {tostring(effect.building)}`)
		end
		if not positive(effect.amount) then
			fail("build needs a positive amount")
		end
		if not Effects.isRegion(vocab, effect.at) then
			fail(`unknown region {tostring(effect.at)}`)
		end
	elseif kind == "units" then
		if not has(vocab.units, effect.unit) then
			fail(`unknown unit {tostring(effect.unit)}`)
		end
		if not positive(effect.amount) then
			fail("units needs a positive amount")
		end
		if not has({ "brigade", "division", "wing", "ship" }, effect.size) then
			fail("units needs size brigade, division, wing or ship")
		end
		if not Effects.isRegion(vocab, effect.at) then
			fail(`unknown region {tostring(effect.at)}`)
		end
	elseif kind == "modifier" then
		if not has(vocab.stats, effect.stat) then
			fail(`unknown stat {tostring(effect.stat)}`)
		end
		if type(effect.amount) ~= "number" or effect.amount == 0 then
			fail("modifier needs a non-zero amount")
		end
		if effect.minutes ~= nil and not positive(effect.minutes) then
			fail("modifier minutes must be positive")
		end
	elseif kind == "unlock" then
		local u = effect.unlock or ""
		local prefix, name = string.match(u, "^(%l+):(.+)$")
		local lists = { unit = vocab.units, template = vocab.templates, feature = vocab.features }
		local list = prefix and lists[prefix]
		if not list or not has(list, name) then
			fail(`unknown unlock {u}`)
		end
	elseif kind == "researchSlot" then
		if not positive(effect.amount) then
			fail("researchSlot needs a positive amount")
		end
	elseif kind == "general" then
		if effect.trait ~= nil and not has(vocab.traits, effect.trait) then
			fail(`unknown trait {effect.trait}`)
		end
		if effect.amount ~= nil and not positive(effect.amount) then
			fail("general amount (traits to pick from) must be positive")
		end
	elseif kind == "generalSkill" then
		if not has(vocab.skills, effect.stat) then
			fail(`unknown skill {tostring(effect.stat)}`)
		end
		if not positive(effect.amount) then
			fail("generalSkill needs a positive amount")
		end
		if effect.scope ~= "all" and effect.scope ~= "one" then
			fail("generalSkill scope must be all or one")
		end
	elseif kind == "manpower" then
		if not positive(effect.amount) then
			fail("manpower needs a positive amount")
		end
	elseif kind == "warGoal" then
		if not Effects.isTag(effect.target) then
			fail(`warGoal target must be a nation tag, got {tostring(effect.target)}`)
		end
	elseif kind == "diplomacy" then
		if not has(vocab.diplomacy, effect.action) then
			fail(`unknown diplomacy action {tostring(effect.action)}`)
		end
		for _, tag in effect.targets or NO_STRINGS do
			if not Effects.isTag(tag) then
				fail(`diplomacy target must be a nation tag, got {tostring(tag)}`)
			end
		end
	elseif kind == "special" then
		if not has(vocab.specials, effect.special) then
			fail(`unknown special {tostring(effect.special)}`)
		end
	else
		fail(`unknown effect kind {tostring(kind)}`)
	end
	return errors
end

return Effects
