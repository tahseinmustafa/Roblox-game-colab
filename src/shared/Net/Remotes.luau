--!strict
-- RemoteEvents shared by server and client. The server creates them; clients wait for them.
-- Clients only ever send intents. The server validates every intent before acting.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local FOLDER_NAME = "Net"

local NAMES = {
	"ClientReady", -- client -> server: listeners are connected, send me a snapshot
	"Snapshot", -- server -> one client: buffer (ProvinceCodec snapshot)
	"Deltas", -- server -> all clients: buffer (ProvinceCodec deltas), once per tick with changes
	"DevSetOwner", -- client -> server: (provinceId, nationIndex); honored only in Studio
	"Units", -- server -> clients: buffer (UnitCodec snapshot to one client, deltas to all)
	"OrderMove", -- client -> server: ({ divisionId }, targetProvinceId); 0 = hold
	"OrderArmy", -- client -> server: ({ divisionId }, "front" | "offensive", provinceId)
	"Plans", -- server -> one player: their nation's armies, { PlanCodec.Plan } (rare, small)
	"MatchInfo", -- server -> clients: scores, speed, pause and result (a small table, every few game hours)
	"SetSpeed", -- client -> server: a speed from Config.Clock.SpeedOptions, or 0 to pause; Studio only
	"Avatar", -- client -> server: (wantAvatar: boolean) spawn or remove the walking avatar
	"Focus", -- server -> one player: their nation's focus state (Focus.View), on change
	"FocusOrder", -- client -> server: ("start", focusId) | ("cancel") | ("party", partyId)
	"Settings", -- server -> one player: saved settings table; client -> server: (key, value)
	"Notice", -- server -> one player: a short message for the order hint (why an order failed)
	"PickNation", -- client -> server: (nationIndex) the nation this player wants to play
}

export type Remotes = {
	ClientReady: RemoteEvent,
	Snapshot: RemoteEvent,
	Deltas: RemoteEvent,
	DevSetOwner: RemoteEvent,
	Units: RemoteEvent,
	OrderMove: RemoteEvent,
	OrderArmy: RemoteEvent,
	Plans: RemoteEvent,
	MatchInfo: RemoteEvent,
	SetSpeed: RemoteEvent,
	Avatar: RemoteEvent,
	Focus: RemoteEvent,
	FocusOrder: RemoteEvent,
	Settings: RemoteEvent,
	Notice: RemoteEvent,
	PickNation: RemoteEvent,
}

local Remotes = {}

function Remotes.get(): Remotes
	local folder: Instance
	if RunService:IsServer() then
		local existing = ReplicatedStorage:FindFirstChild(FOLDER_NAME)
		if existing then
			folder = existing
		else
			folder = Instance.new("Folder")
			folder.Name = FOLDER_NAME
			for _, name in NAMES do
				local remote = Instance.new("RemoteEvent")
				remote.Name = name
				remote.Parent = folder
			end
			folder.Parent = ReplicatedStorage
		end
	else
		folder = ReplicatedStorage:WaitForChild(FOLDER_NAME)
	end

	local result = {}
	for _, name in NAMES do
		result[name] = folder:WaitForChild(name)
	end
	return result :: any
end

return Remotes
