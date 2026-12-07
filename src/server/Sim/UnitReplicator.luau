--!strict
-- Turns World divisions into UnitCodec messages (issue #29): a full snapshot for joining clients,
-- and per-tick deltas holding only units whose wire state changed. No Roblox APIs, so it runs
-- headless in Lune.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local UnitCodec = require(ReplicatedStorage.Shared.Net.UnitCodec)
local Divisions = require(script.Parent.Divisions)
local Pathing = require(script.Parent.Pathing)
local World = require(script.Parent.World)

export type UnitReplicator = {
	world: World.World,
	templateIndex: { [string]: number },
	sent: { [number]: UnitCodec.Unit }, -- what clients have, by division id
	sentHour: number,

	view: (self: UnitReplicator, d: Divisions.Division) -> UnitCodec.Unit,
	snapshot: (self: UnitReplicator) -> buffer,
	takeDeltas: (self: UnitReplicator) -> buffer?,
}

local UnitReplicator = {}

local function view(self: UnitReplicator, d: Divisions.Division): UnitCodec.Unit
	local world = self.world
	local nextProvince = d.path[1] or 0
	local progress = 0
	if nextProvince ~= 0 and d.progress > 0 then
		local need = Pathing.stepHours(world.index, world.rules, d.location, nextProvince, d.stats.speed)
		if d.retreating then
			need *= 0.5
		end
		progress = math.clamp(d.progress / math.max(need, 1e-6), 0, 1)
	end
	local battle = world.inBattle[d.id] or 0
	return {
		id = d.id,
		nation = d.nation,
		template = self.templateIndex[d.template] or 0,
		location = d.location,
		nextProvince = nextProvince,
		target = d.path[#d.path] or 0,
		progress = progress,
		strength = d.strength / math.max(d.stats.maxStrength, 1e-6),
		organization = d.organization / math.max(d.stats.maxOrganization, 1e-6),
		retreating = d.retreating,
		inBattle = battle ~= 0,
		attacking = d.attacking ~= 0,
		battle = battle,
	}
end

local function sortedIds(world: World.World): { number }
	local ids = {}
	for id in world.divisions do
		table.insert(ids, id)
	end
	table.sort(ids)
	return ids
end

-- Everything, for a joining client. Does not change what deltas will be sent to others.
local function snapshot(self: UnitReplicator): buffer
	local units = {}
	for _, id in sortedIds(self.world) do
		table.insert(units, view(self, self.world.divisions[id]))
	end
	return UnitCodec.encode({ snapshot = true, hour = self.world.hour, units = units, removed = {} })
end

-- Changes since the last call, or nil when nothing changed (not even the game hour).
local function takeDeltas(self: UnitReplicator): buffer?
	local units, removed = {}, {}
	for _, id in sortedIds(self.world) do
		local unit = view(self, self.world.divisions[id])
		local previous = self.sent[id]
		if not previous or not UnitCodec.same(previous, unit) then
			table.insert(units, unit)
			self.sent[id] = UnitCodec.quantize(unit)
		end
	end
	for id in self.sent do
		if not self.world.divisions[id] then
			table.insert(removed, id)
		end
	end
	table.sort(removed)
	for _, id in removed do
		self.sent[id] = nil
	end
	if #units == 0 and #removed == 0 and self.world.hour == self.sentHour then
		return nil
	end
	self.sentHour = self.world.hour
	return UnitCodec.encode({ snapshot = false, hour = self.world.hour, units = units, removed = removed })
end

function UnitReplicator.new(world: World.World): UnitReplicator
	local templateIndex = {}
	for i, id in UnitCodec.templateIds(world.era.templates) do
		templateIndex[id] = i
	end
	return {
		world = world,
		templateIndex = templateIndex,
		sent = {},
		sentHour = -1,
		view = view,
		snapshot = snapshot,
		takeDeltas = takeDeltas,
	}
end

return UnitReplicator
