--!strict
-- National focus progress per nation (docs/design/15-national-focus.md): one focus slot, real-time
-- durations, choices that lock, cancel keeps half the progress. Era-agnostic: the focus pack comes
-- from data/<era>/focus. Pure apart from World.spawn, so it runs in Lune tests.
--
-- Prototype scope: only effects the land simulation can show are applied (free divisions at the
-- capital, FocusTree.liveTemplate). Every other effect is shown as "not in this build" in the panel.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local FocusTree = require(Shared.Content.FocusTree)
local World = require(script.Parent.World)

export type NationFocus = {
	party: string,
	done: { [string]: boolean },
	repeats: { [string]: number }, -- repeatable focus id -> times completed
	current: string?,
	progress: number, -- seconds into the current focus
	saved: { [string]: number }, -- seconds kept from cancelled focuses
	version: number, -- bumps on every change worth sending
}

export type Focuses = {
	pack: FocusTree.FocusPack,
	byId: { [string]: FocusTree.Focus },
	lists: { [number]: { FocusTree.Focus } }, -- per nation: shared, flavor, then repeatables
	nations: { [number]: NationFocus },
}

-- Sent to the owning player only. Plain table, small.
export type View = {
	party: string,
	done: { string },
	repeats: { [string]: number },
	current: string, -- "" = none
	progress: number,
	total: number,
	partyLocked: boolean,
	running: boolean?, -- false while the clock is stopped (Studio pause, match over)
}

local Focus = {}

local CANCEL_KEEPS = 0.5

function Focus.new(pack: FocusTree.FocusPack, tags: { string }): Focuses
	local byId: { [string]: FocusTree.Focus } = {}
	local function add(list: { FocusTree.Focus }, focuses: { FocusTree.Focus })
		for _, f in focuses do
			byId[f.id] = f
			table.insert(list, f)
		end
	end
	local lists, nations = {}, {}
	for nation, tag in tags do
		local list = {}
		add(list, pack.shared.focuses)
		local flavor = FocusTree.flavorFor(pack, tag)
		if flavor then
			add(list, flavor.focuses)
		end
		add(list, pack.repeatables)
		lists[nation] = list
		nations[nation] = {
			party = FocusTree.startingParty(pack, tag),
			done = {},
			repeats = {},
			current = nil,
			progress = 0,
			saved = {},
			version = 1,
		}
	end
	return { pack = pack, byId = byId, lists = lists, nations = nations }
end

local function seconds(f: FocusTree.Focus): number
	return f.minutes * 60
end

local function isRepeatable(f: FocusTree.Focus): boolean
	return f.column == "repeatable"
end

-- Whether `nation` may start focus `id` now, and the reason code if not.
function Focus.canStart(
	focuses: Focuses,
	nation: number,
	id: string,
	conditions: { [string]: boolean }?
): (boolean, string?)
	local n = focuses.nations[nation]
	local f = focuses.byId[id]
	if not n or not f or not table.find(focuses.lists[nation], f) then
		return false, "unknown"
	end
	if n.current ~= nil then
		return false, "busy"
	end
	local ctx: FocusTree.Context = { party = n.party, done = n.done, conditions = conditions }
	if isRepeatable(f) then
		-- Repeatables never count as done; only their requirements gate them.
		local probe = table.clone(f)
		probe.id = "\0" .. f.id
		return FocusTree.canStart(probe :: any, ctx)
	end
	return FocusTree.canStart(f, ctx)
end

function Focus.start(
	focuses: Focuses,
	nation: number,
	id: string,
	conditions: { [string]: boolean }?
): (boolean, string?)
	local ok, reason = Focus.canStart(focuses, nation, id, conditions)
	if not ok then
		return false, reason
	end
	local n = focuses.nations[nation]
	n.current = id
	n.progress = n.saved[id] or 0
	n.saved[id] = nil
	n.version += 1
	return true, nil
end

function Focus.cancel(focuses: Focuses, nation: number)
	local n = focuses.nations[nation]
	if not n or not n.current then
		return
	end
	n.saved[n.current] = n.progress * CANCEL_KEEPS
	n.current = nil
	n.progress = 0
	n.version += 1
end

-- A player takes over a nation the AI ran: stop the AI's focus but keep all its progress, so the
-- player chooses freely and loses nothing if they pick the same one (playtest #32, I10).
function Focus.handOver(focuses: Focuses, nation: number)
	local n = focuses.nations[nation]
	if not n or not n.current then
		return
	end
	n.saved[n.current] = n.progress
	n.current = nil
	n.progress = 0
	n.version += 1
end

-- Party is picked at the start: it can change only before the first focus starts or finishes.
-- Switching later (with its cost) comes with the economy (docs/design/15, Switching party).
function Focus.setParty(focuses: Focuses, nation: number, party: string): boolean
	local n = focuses.nations[nation]
	if not n or n.current ~= nil or next(n.done) ~= nil or next(n.repeats) ~= nil then
		return false
	end
	local known = false
	for _, p in focuses.pack.parties do
		known = known or p.id == party
	end
	if not known or n.party == party then
		return false
	end
	n.party = party
	n.version += 1
	return true
end

export type Completed = { nation: number, focus: FocusTree.Focus }

-- Advance every running focus by `dt` real seconds. Returns the focuses that finished.
function Focus.tick(focuses: Focuses, dt: number): { Completed }
	local completed: { Completed } = {}
	for nation, n in focuses.nations do
		local id = n.current
		if id then
			local f = focuses.byId[id]
			n.progress += dt
			if n.progress >= seconds(f) then
				n.current = nil
				n.progress = 0
				if isRepeatable(f) then
					n.repeats[id] = (n.repeats[id] or 0) + 1
				else
					n.done[id] = true
				end
				n.version += 1
				table.insert(completed, { nation = nation, focus = f })
			end
		end
	end
	return completed
end

-- First startable focus in tree order: the AI's simplest plan.
function Focus.pickFor(focuses: Focuses, nation: number, conditions: { [string]: boolean }?): string?
	local list = focuses.lists[nation]
	if not list then
		return nil
	end
	for _, f in list do
		if Focus.canStart(focuses, nation, f.id, conditions) then
			return f.id
		end
	end
	return nil
end

-- Conditions from the era vocabulary that the land simulation can answer.
function Focus.conditions(world: World.World, nation: number): { [string]: boolean }
	local atWarWithMajor = false
	for other, n in world.index.nations do
		if n.major ~= false and World.atWar(world, nation, other) then
			atWarWithMajor = true
			break
		end
	end
	return { at_war_with_major = atWarWithMajor }
end

-- Where a free unit appears: the capital if the nation holds it, else any land it controls.
local function spawnProvince(world: World.World, nation: number): number?
	local capital = world.index.nations[nation].capital
	if capital and world.state.controllers[capital] == nation then
		return capital
	end
	for id, p in world.index.map.provinces do
		if p.kind == "land" and world.state.controllers[id] == nation then
			return id
		end
	end
	return nil
end

-- Apply a finished focus's effects that the land simulation supports. Returns how many effects
-- were applied and how many are not in this build yet.
function Focus.apply(
	world: World.World,
	nation: number,
	f: FocusTree.Focus,
	pack: FocusTree.FocusPack
): (number, number)
	local applied, skipped = 0, 0
	for _, e in f.effects do
		local template = FocusTree.liveTemplate(pack, e)
		local province = if template and world.era.templates[template]
			then spawnProvince(world, nation)
			else nil
		if template and province then
			for _ = 1, math.max(1, e.amount or 1) do
				World.spawn(world, nation, template, province)
			end
			applied += 1
		else
			skipped += 1
		end
	end
	return applied, skipped
end

function Focus.view(focuses: Focuses, nation: number): View?
	local n = focuses.nations[nation]
	if not n then
		return nil
	end
	local done = {}
	for id in n.done do
		table.insert(done, id)
	end
	table.sort(done)
	local current = n.current
	return {
		party = n.party,
		done = done,
		repeats = table.clone(n.repeats),
		current = current or "",
		progress = n.progress,
		total = if current then seconds(focuses.byId[current]) else 0,
		partyLocked = current ~= nil or #done > 0 or next(n.repeats) ~= nil,
	}
end

return Focus
