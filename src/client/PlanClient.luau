--!strict
-- The local player's battle plans (issue #30): their nation's armies with front and arrow orders,
-- sent by the server whenever they change.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Remotes = require(Shared.Net.Remotes)
local Signal = require(Shared.Signal)

export type Plan = {
	id: number,
	enemy: number, -- nation index the army faces
	target: number, -- offensive arrow target province, 0 = hold the front
	divisions: { number },
}

export type PlanClient = {
	plans: { Plan },
	changed: Signal.Signal<>,
}

local PlanClient = {}

function PlanClient.start(): PlanClient
	local remotes = Remotes.get()
	local self: PlanClient = { plans = {}, changed = Signal.new() }
	remotes.Plans.OnClientEvent:Connect(function(plans: { Plan })
		self.plans = plans
		self.changed:fire()
	end)
	return self
end

return PlanClient
