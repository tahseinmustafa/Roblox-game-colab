--!strict
-- National focus data: types, validation and the rules for when a focus can start.
-- Pure and era-agnostic; content lives in data/<era>/focus/. Design: docs/design/15 and 16.

local Effects = require(script.Parent.Effects)

export type Column = "root" | "industry" | "military" | "political" | "capstone" | "repeatable"

export type Focus = {
	id: string, -- unique across the whole focus pack
	name: string,
	desc: string, -- tooltip text players see
	column: Column,
	minutes: number,
	-- Prerequisites as groups: a group passes when any id in it is done. All groups must pass,
	-- or `requiresCount` of them (capstones use 2 of 3).
	requires: { { string } }?,
	requiresCount: number?,
	exclusiveWith: { string }?, -- taking this locks these, and the reverse
	parties: { string }?, -- visible only to these parties; nil = everyone
	condition: string?, -- extra gate from the era Vocabulary, checked at start time
	faction: boolean?, -- effect reaches the whole faction
	effects: { Effects.Effect },
}

export type Tree = {
	id: string,
	name: string,
	kind: "shared" | "flavor",
	nation: string?, -- flavor trees: nation tag
	historicalParty: string?, -- flavor trees
	focuses: { Focus },
}

export type CrisisFocus = {
	id: string,
	name: string,
	desc: string,
	seconds: number,
	trigger: string,
	effects: { Effects.Effect },
}

export type Party = {
	id: string,
	name: string,
	rule: string, -- identity rule shown to players
	faction: string?, -- faction this party may join besides custom ones
	effects: { Effects.Effect },
}

export type SwitchCost = {
	politicalPower: number,
	outputPenalty: number, -- percent factory output lost while the penalty lasts
	penaltyMinutes: number,
	delayMinutes: number,
	cooldownMinutes: number,
}

export type FocusPack = {
	parties: { Party },
	switchCost: SwitchCost,
	shared: Tree,
	repeatables: { Focus }, -- unlock after the shared capstone
	crisis: { CrisisFocus },
	flavor: { [string]: Tree }, -- by nation tag
	-- Map nation tags that use a flavor tree under another tag (a scenario's own tag naming).
	tagAliases: { [string]: string }?,
	-- Starting party by nation tag for nations without a flavor tree; others default to the
	-- flavor tree's historical party, then "non_aligned".
	startingParties: { [string]: string }?,
	-- Free-unit effects the land simulation can field today: era unit name -> division template.
	-- Effects not covered here are shown as "not in this build yet".
	unitTemplates: { [string]: string }?,
}

export type Context = {
	party: string,
	done: { [string]: boolean },
	conditions: { [string]: boolean }?,
}

local FocusTree = {}

local NO_STRINGS: { string } = {}
local NO_GROUPS: { { string } } = {}
local NO_MAP: { [string]: string } = {}

local COLUMNS = { "root", "industry", "military", "political", "capstone", "repeatable" }
local MAX_NAME = 32 -- fits a focus card at phone width (guess)

function FocusTree.isVisible(focus: Focus, party: string): boolean
	return focus.parties == nil or table.find(focus.parties, party) ~= nil
end

function FocusTree.visible(tree: Tree, party: string): { Focus }
	local out = {}
	for _, f in tree.focuses do
		if FocusTree.isVisible(f, party) then
			table.insert(out, f)
		end
	end
	return out
end

local function requirementsMet(focus: Focus, done: { [string]: boolean }): boolean
	local groups = focus.requires
	if not groups or #groups == 0 then
		return true
	end
	local passed = 0
	for _, group in groups do
		for _, id in group do
			if done[id] then
				passed += 1
				break
			end
		end
	end
	return passed >= (focus.requiresCount or #groups)
end

-- Whether `focus` can be started now. Returns false and a reason code otherwise:
-- "done", "party", "locked", "requires", "condition".
function FocusTree.canStart(focus: Focus, ctx: Context): (boolean, string?)
	if ctx.done[focus.id] then
		return false, "done"
	end
	if not FocusTree.isVisible(focus, ctx.party) then
		return false, "party"
	end
	for _, other in focus.exclusiveWith or NO_STRINGS do
		if ctx.done[other] then
			return false, "locked"
		end
	end
	if not requirementsMet(focus, ctx.done) then
		return false, "requires"
	end
	if focus.condition and not (ctx.conditions and ctx.conditions[focus.condition]) then
		return false, "condition"
	end
	return true, nil
end

-- Completes focuses in list order (or the given order) until nothing more can start.
-- Returns the ids completed. Used by tests and by the AI's simplest plan.
function FocusTree.runOut(focuses: { Focus }, ctx: Context): { string }
	local done = table.clone(ctx.done)
	local runCtx: Context = { party = ctx.party, done = done, conditions = ctx.conditions }
	local order = {}
	local progressed = true
	while progressed do
		progressed = false
		for _, f in focuses do
			if FocusTree.canStart(f, runCtx) then
				done[f.id] = true
				table.insert(order, f.id)
				progressed = true
				break
			end
		end
	end
	return order
end

local function validateFocusShape(vocab: Effects.Vocabulary, f: Focus, where: string, errors: { string })
	local function fail(msg: string)
		table.insert(errors, `{where}: {msg}`)
	end
	if type(f.id) ~= "string" or not string.match(f.id, "^[%l%d_]+$") then
		fail(`id must be snake_case, got {tostring(f.id)}`)
	end
	if type(f.name) ~= "string" or #f.name == 0 or #f.name > MAX_NAME then
		fail(`name must be 1 to {MAX_NAME} characters`)
	end
	if type(f.desc) ~= "string" or #f.desc == 0 then
		fail("desc is empty")
	end
	if not table.find(COLUMNS, f.column) then
		fail(`unknown column {tostring(f.column)}`)
	end
	if type(f.minutes) ~= "number" or f.minutes <= 0 then
		fail("minutes must be positive")
	end
	if #f.effects == 0 then
		fail("a focus needs at least one effect")
	end
	for i, e in f.effects do
		for _, msg in Effects.validate(vocab, e, `effect {i}`) do
			fail(msg)
		end
	end
	for _, p in f.parties or NO_STRINGS do
		if not table.find(vocab.parties, p) then
			fail(`unknown party {p}`)
		end
	end
	if f.condition and not table.find(vocab.conditions, f.condition) then
		fail(`unknown condition {f.condition}`)
	end
	if f.requiresCount and (not f.requires or f.requiresCount < 1 or f.requiresCount > #f.requires) then
		fail("requiresCount must be between 1 and the number of requirement groups")
	end
end

-- Checks a tree's focuses: shape, references, symmetric exclusives, one root and one capstone,
-- and no cycles. `extraIds` are ids outside the tree that requirements may name.
local function validateTree(
	vocab: Effects.Vocabulary,
	tree: Tree,
	extraIds: { [string]: boolean },
	seen: { [string]: string },
	errors: { string }
)
	local byId: { [string]: Focus } = {}
	local roots, capstones = 0, 0
	for i, f in tree.focuses do
		local where = `{tree.id}.{f.id or i}`
		validateFocusShape(vocab, f, where, errors)
		if seen[f.id] then
			table.insert(errors, `{where}: duplicate id (also in {seen[f.id]})`)
		end
		seen[f.id] = tree.id
		byId[f.id] = f
		if f.column == "root" then
			roots += 1
			if f.requires then
				table.insert(errors, `{where}: the root cannot have requirements`)
			end
		elseif f.column == "capstone" then
			capstones += 1
		elseif f.column == "repeatable" then
			table.insert(errors, `{where}: repeatables belong in the pack's repeatables list`)
		end
		if f.column ~= "root" and not f.requires then
			table.insert(errors, `{where}: only the root may have no requirements`)
		end
	end
	if roots ~= 1 then
		table.insert(errors, `{tree.id}: needs exactly one root, has {roots}`)
	end
	if capstones ~= 1 then
		table.insert(errors, `{tree.id}: needs exactly one capstone, has {capstones}`)
	end

	for _, f in tree.focuses do
		local where = `{tree.id}.{f.id}`
		for _, group in f.requires or NO_GROUPS do
			if #group == 0 then
				table.insert(errors, `{where}: empty requirement group`)
			end
			for _, id in group do
				if not byId[id] and not extraIds[id] then
					table.insert(errors, `{where}: requires unknown focus {id}`)
				end
			end
		end
		for _, other in f.exclusiveWith or NO_STRINGS do
			local o = byId[other]
			if not o then
				table.insert(errors, `{where}: exclusive with unknown focus {other}`)
			elseif not table.find(o.exclusiveWith or NO_STRINGS, f.id) then
				table.insert(errors, `{where}: exclusive with {other}, but not the reverse`)
			end
		end
	end

	-- Cycle check over the requirement graph (depth-first, colors).
	local state: { [string]: number } = {}
	local function visit(id: string, path: string): boolean
		if state[id] == 1 then
			table.insert(errors, `{tree.id}: requirement cycle {path}`)
			return false
		end
		if state[id] == 2 or not byId[id] then
			return true
		end
		state[id] = 1
		for _, group in byId[id].requires or NO_GROUPS do
			for _, dep in group do
				if not visit(dep, `{path} -> {dep}`) then
					return false
				end
			end
		end
		state[id] = 2
		return true
	end
	for _, f in tree.focuses do
		visit(f.id, f.id)
	end
end

-- Returns a list of problems; empty means the pack is valid.
function FocusTree.validate(pack: FocusPack, vocab: Effects.Vocabulary): { string }
	local errors: { string } = {}
	local seen: { [string]: string } = {}

	local partyIds = {}
	for _, p in pack.parties do
		partyIds[p.id] = true
		if not table.find(vocab.parties, p.id) then
			table.insert(errors, `party {p.id}: not in the vocabulary`)
		end
		for i, e in p.effects do
			for _, msg in Effects.validate(vocab, e, `party {p.id} effect {i}`) do
				table.insert(errors, msg)
			end
		end
	end
	for _, id in vocab.parties do
		if not partyIds[id] then
			table.insert(errors, `party {id}: in the vocabulary but has no definition`)
		end
	end

	local c = pack.switchCost
	if not (c.politicalPower > 0 and c.outputPenalty > 0 and c.penaltyMinutes > 0) then
		table.insert(errors, "switchCost: political power, output penalty and its minutes must be positive")
	end
	if c.delayMinutes < 0 or c.cooldownMinutes < 0 then
		table.insert(errors, "switchCost: delay and cooldown cannot be negative")
	end

	if pack.shared.kind ~= "shared" then
		table.insert(errors, `{pack.shared.id}: shared tree must have kind "shared"`)
	end
	validateTree(vocab, pack.shared, {}, seen, errors)

	local sharedIds: { [string]: boolean } = {}
	for _, f in pack.shared.focuses do
		sharedIds[f.id] = true
	end
	for i, f in pack.repeatables do
		local where = `repeatable.{f.id or i}`
		validateFocusShape(vocab, f, where, errors)
		if f.column ~= "repeatable" then
			table.insert(errors, `{where}: column must be "repeatable"`)
		end
		for _, group in f.requires or NO_GROUPS do
			for _, id in group do
				if not sharedIds[id] then
					table.insert(errors, `{where}: requires {id}, which is not in the shared tree`)
				end
			end
		end
		if seen[f.id] then
			table.insert(errors, `{where}: duplicate id`)
		end
		seen[f.id] = "repeatable"
	end

	for i, cr in pack.crisis do
		local where = `crisis.{cr.id or i}`
		if not table.find(vocab.triggers, cr.trigger) then
			table.insert(errors, `{where}: unknown trigger {tostring(cr.trigger)}`)
		end
		if type(cr.seconds) ~= "number" or cr.seconds <= 0 then
			table.insert(errors, `{where}: seconds must be positive`)
		end
		if #cr.effects == 0 then
			table.insert(errors, `{where}: needs at least one effect`)
		end
		for j, e in cr.effects do
			for _, msg in Effects.validate(vocab, e, `{where} effect {j}`) do
				table.insert(errors, msg)
			end
		end
		if seen[cr.id] then
			table.insert(errors, `{where}: duplicate id`)
		end
		seen[cr.id] = "crisis"
	end

	for tag, tree in pack.flavor do
		if tree.kind ~= "flavor" then
			table.insert(errors, `{tree.id}: flavor tree must have kind "flavor"`)
		end
		if tree.nation ~= tag or not Effects.isTag(tag) then
			table.insert(errors, `{tree.id}: nation must match its key {tag}`)
		end
		if not tree.historicalParty or not partyIds[tree.historicalParty] then
			table.insert(errors, `{tree.id}: unknown historical party {tostring(tree.historicalParty)}`)
		end
		validateTree(vocab, tree, {}, seen, errors)
	end

	for tag, target in pack.tagAliases or NO_MAP do
		if not Effects.isTag(tag) or not pack.flavor[target] then
			table.insert(errors, `tagAliases.{tag}: must name a flavor tree, got {tostring(target)}`)
		end
	end
	for unit in pack.unitTemplates or NO_MAP do
		if not table.find(vocab.units, unit) then
			table.insert(errors, `unitTemplates.{unit}: not a unit in the vocabulary`)
		end
	end
	for tag, party in pack.startingParties or NO_MAP do
		if not Effects.isTag(tag) or not partyIds[party] then
			table.insert(errors, `startingParties.{tag}: unknown party {tostring(party)}`)
		end
	end

	return errors
end

-- The flavor tree a nation tag uses, if any.
function FocusTree.flavorFor(pack: FocusPack, tag: string): Tree?
	local aliases = pack.tagAliases or NO_MAP
	return pack.flavor[aliases[tag] or tag]
end

-- The division template a "free division at home" effect spawns, or nil if this build cannot
-- apply the effect yet.
function FocusTree.liveTemplate(pack: FocusPack, e: Effects.Effect): string?
	if e.kind ~= "units" or (e.size ~= nil and e.size ~= "division") then
		return nil
	end
	local at = e.at
	if not (at == nil or at == "capital" or at == "home" or at == "capital_region") then
		return nil
	end
	local templates = pack.unitTemplates or NO_MAP
	return templates[e.unit or ""]
end

-- The party a nation starts the match with.
function FocusTree.startingParty(pack: FocusPack, tag: string): string
	local flavor = FocusTree.flavorFor(pack, tag)
	local parties = pack.startingParties or NO_MAP
	return parties[tag] or (flavor and flavor.historicalParty) or "non_aligned"
end

return FocusTree
