--!strict
-- Client mirror of server divisions (issue #29). Read-only: it changes only from server unit
-- messages. Other client systems listen to `changed`.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Remotes = require(Shared.Net.Remotes)
local Signal = require(Shared.Signal)
local UnitCodec = require(Shared.Net.UnitCodec)

export type UnitClient = {
	units: { [number]: UnitCodec.Unit },
	hour: number,
	ready: boolean,
	changed: Signal.Signal<>, -- fires after every applied message
}

local UnitClient = {}

function UnitClient.start(): UnitClient
	local remotes = Remotes.get()
	local self: UnitClient = {
		units = {},
		hour = 0,
		ready = false,
		changed = Signal.new(),
	}

	remotes.Units.OnClientEvent:Connect(function(payload: buffer)
		local message = UnitCodec.decode(payload)
		if message.snapshot then
			table.clear(self.units)
			self.ready = true
		elseif not self.ready then
			return -- the snapshot that follows ClientReady already includes this change
		end
		for _, unit in message.units do
			self.units[unit.id] = unit
		end
		for _, id in message.removed do
			self.units[id] = nil
		end
		self.hour = message.hour
		self.changed:fire()
	end)

	-- ProvinceClient sends ClientReady; the server answers with both snapshots.
	return self
end

return UnitClient
