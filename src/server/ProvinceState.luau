--!strict
-- Server-authoritative province state (docs/design/13-tech-architecture.md#simulation).
-- Plain tables keyed by integer province id. No Roblox APIs, so it is unit-tested in tests/.
-- Changes are collected and flushed once per tick as a single delta batch.

export type Change = { id: number, owner: number, controller: number }

export type ProvinceState = {
	count: number,
	nationCount: number,
	owners: { number }, -- nation index, 0 = none
	controllers: { number }, -- who holds it now; differs from owner when occupied
	dirty: { [number]: boolean },

	setOwner: (self: ProvinceState, id: number, nation: number) -> boolean,
	setController: (self: ProvinceState, id: number, nation: number) -> boolean,
	takeChanges: (self: ProvinceState) -> { Change },
}

local ProvinceState = {}

local function checkArgs(self: ProvinceState, id: number, nation: number): boolean
	return id == math.floor(id)
		and id >= 1
		and id <= self.count
		and nation == math.floor(nation)
		and nation >= 0
		and nation <= self.nationCount
end

-- Transfers ownership; the new owner also takes control. Returns false for invalid input.
local function setOwner(self: ProvinceState, id: number, nation: number): boolean
	if not checkArgs(self, id, nation) then
		return false
	end
	if self.owners[id] ~= nation or self.controllers[id] ~= nation then
		self.owners[id] = nation
		self.controllers[id] = nation
		self.dirty[id] = true
	end
	return true
end

-- Occupation: control changes, ownership stays.
local function setController(self: ProvinceState, id: number, nation: number): boolean
	if not checkArgs(self, id, nation) then
		return false
	end
	if self.controllers[id] ~= nation then
		self.controllers[id] = nation
		self.dirty[id] = true
	end
	return true
end

-- Returns changes since the last call, sorted by id, and clears them.
local function takeChanges(self: ProvinceState): { Change }
	local changes: { Change } = {}
	for id in self.dirty do
		table.insert(changes, { id = id, owner = self.owners[id], controller = self.controllers[id] })
	end
	table.sort(changes, function(a, b)
		return a.id < b.id
	end)
	table.clear(self.dirty)
	return changes
end

function ProvinceState.new(startOwners: { number }, nationCount: number): ProvinceState
	return {
		count = #startOwners,
		nationCount = nationCount,
		owners = table.clone(startOwners),
		controllers = table.clone(startOwners),
		dirty = {},
		setOwner = setOwner,
		setController = setController,
		takeChanges = takeChanges,
	}
end

return ProvinceState
