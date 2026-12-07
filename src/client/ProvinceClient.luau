--!strict
-- Client mirror of server province state. Read-only: it changes only from server snapshots and
-- deltas. Other client systems listen to `changed`.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local ProvinceCodec = require(Shared.Net.ProvinceCodec)
local Remotes = require(Shared.Net.Remotes)
local Signal = require(Shared.Signal)

export type ProvinceClient = {
	owners: { number },
	controllers: { number },
	serverTick: number,
	ready: boolean,
	changed: Signal.Signal<{ number }>, -- province ids whose owner or controller changed
	synced: Signal.Signal<number>, -- fires with the server tick on every snapshot or delta batch
}

local ProvinceClient = {}

function ProvinceClient.start(startOwners: { number }): ProvinceClient
	local remotes = Remotes.get()
	local self: ProvinceClient = {
		owners = table.clone(startOwners),
		controllers = table.clone(startOwners),
		serverTick = 0,
		ready = false,
		changed = Signal.new(),
		synced = Signal.new(),
	}

	local function apply(ids: { number }, owners: { number }, controllers: { number })
		local changedIds = {}
		for i, id in ids do
			if self.owners[id] ~= owners[i] or self.controllers[id] ~= controllers[i] then
				self.owners[id] = owners[i]
				self.controllers[id] = controllers[i]
				table.insert(changedIds, id)
			end
		end
		if #changedIds > 0 then
			self.changed:fire(changedIds)
		end
	end

	remotes.Snapshot.OnClientEvent:Connect(function(payload: buffer)
		local serverTick, owners, controllers = ProvinceCodec.decodeSnapshot(payload)
		local ids = table.create(#owners, 0)
		for id = 1, #owners do
			ids[id] = id
		end
		self.serverTick = serverTick
		self.ready = true
		apply(ids, owners, controllers)
		self.synced:fire(serverTick)
	end)

	remotes.Deltas.OnClientEvent:Connect(function(payload: buffer)
		if not self.ready then
			return -- the snapshot that follows ClientReady already includes this change
		end
		local serverTick, changes = ProvinceCodec.decodeDeltas(payload)
		local ids, owners, controllers = {}, {}, {}
		for i, change in changes do
			ids[i], owners[i], controllers[i] = change.id, change.owner, change.controller
		end
		self.serverTick = serverTick
		apply(ids, owners, controllers)
		self.synced:fire(serverTick)
	end)

	remotes.ClientReady:FireServer()
	return self
end

return ProvinceClient
