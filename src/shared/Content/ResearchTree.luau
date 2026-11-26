--!strict
-- Research tree data: types, validation and research time with year gates.
-- Pure and era-agnostic; content lives in data/<era>/research/. Design: docs/design/17-research-tree.md.

local Effects = require(script.Parent.Effects)

export type Branch = { id: string, name: string }

export type Tech = {
	id: string,
	name: string,
	desc: string,
	branch: string,
	year: number, -- researching before this in-game year costs extra time
	requires: { string }?, -- all of these first
	startKnown: boolean?, -- every nation starts with it
	effects: { Effects.Effect },
}

-- Base minutes by year: the first band whose `untilYear` is >= the tech's year applies.
export type TimeBand = { untilYear: number, minutes: number }

export type Tree = {
	baseSlots: number,
	maxSlots: number,
	earlyPenalty: number, -- extra time per year early, as a fraction (0.5 = +50%)
	timeBands: { TimeBand },
	branches: { Branch },
	techs: { Tech },
}

local ResearchTree = {}

local NO_STRINGS: { string } = {}

function ResearchTree.baseMinutes(tree: Tree, tech: Tech): number
	for _, band in tree.timeBands do
		if tech.year <= band.untilYear then
			return band.minutes
		end
	end
	return tree.timeBands[#tree.timeBands].minutes
end

-- Real minutes to research `tech` when the in-game year is `currentYear`.
function ResearchTree.minutes(tree: Tree, tech: Tech, currentYear: number): number
	local early = math.max(0, tech.year - currentYear)
	return ResearchTree.baseMinutes(tree, tech) * (1 + tree.earlyPenalty * early)
end

function ResearchTree.canResearch(tech: Tech, known: { [string]: boolean }): (boolean, string?)
	if known[tech.id] then
		return false, "known"
	end
	for _, id in tech.requires or NO_STRINGS do
		if not known[id] then
			return false, "requires"
		end
	end
	return true, nil
end

-- Returns a list of problems; empty means the tree is valid.
function ResearchTree.validate(tree: Tree, vocab: Effects.Vocabulary): { string }
	local errors: { string } = {}
	local function fail(msg: string)
		table.insert(errors, msg)
	end

	if tree.baseSlots < 1 or tree.maxSlots < tree.baseSlots then
		fail("slots: need 1 <= baseSlots <= maxSlots")
	end
	if tree.earlyPenalty < 0 then
		fail("earlyPenalty cannot be negative")
	end
	if #tree.timeBands == 0 then
		fail("timeBands is empty")
	end
	for i = 2, #tree.timeBands do
		if tree.timeBands[i].untilYear <= tree.timeBands[i - 1].untilYear then
			fail("timeBands must be in increasing year order")
		end
	end

	local branchIds: { [string]: boolean } = {}
	for _, b in tree.branches do
		if branchIds[b.id] then
			fail(`branch {b.id}: duplicate`)
		end
		branchIds[b.id] = true
	end

	local byId: { [string]: Tech } = {}
	for i, t in tree.techs do
		local where = `tech {t.id or i}`
		if type(t.id) ~= "string" or not string.match(t.id, "^[%l%d_]+$") then
			fail(`{where}: id must be snake_case`)
		end
		if byId[t.id] then
			fail(`{where}: duplicate id`)
		end
		byId[t.id] = t
		if type(t.name) ~= "string" or #t.name == 0 or #t.name > 32 then
			fail(`{where}: name must be 1 to 32 characters`)
		end
		if type(t.desc) ~= "string" or #t.desc == 0 then
			fail(`{where}: desc is empty`)
		end
		if not branchIds[t.branch] then
			fail(`{where}: unknown branch {tostring(t.branch)}`)
		end
		if type(t.year) ~= "number" or t.year % 1 ~= 0 then
			fail(`{where}: year must be a whole number`)
		end
		if #t.effects == 0 then
			fail(`{where}: needs at least one effect`)
		end
		for j, e in t.effects do
			for _, msg in Effects.validate(vocab, e, `{where} effect {j}`) do
				fail(msg)
			end
		end
	end

	for _, t in tree.techs do
		for _, id in t.requires or NO_STRINGS do
			local dep = byId[id]
			if not dep then
				fail(`tech {t.id}: requires unknown tech {id}`)
			elseif dep.year > t.year then
				fail(`tech {t.id}: requires {id} from a later year ({dep.year} > {t.year})`)
			elseif t.startKnown and not dep.startKnown then
				fail(`tech {t.id}: known at start but requires {id}, which is not`)
			end
		end
	end

	-- Cycle check.
	local state: { [string]: number } = {}
	local function visit(id: string): boolean
		if state[id] == 1 then
			fail(`tech {id}: requirement cycle`)
			return false
		end
		if state[id] == 2 or not byId[id] then
			return true
		end
		state[id] = 1
		for _, dep in byId[id].requires or NO_STRINGS do
			if not visit(dep) then
				return false
			end
		end
		state[id] = 2
		return true
	end
	for _, t in tree.techs do
		visit(t.id)
	end

	return errors
end

return ResearchTree
