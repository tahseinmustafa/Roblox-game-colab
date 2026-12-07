--!strict
-- Per-player settings saved between sessions in a DataStore (counter style for now).
-- The client asks for a change; the server checks the key and value, keeps the table in memory,
-- and saves at most every SAVE_INTERVAL seconds, on leave and on shutdown.
-- In Studio, saving needs Game Settings > Security > "Enable Studio Access to API Services";
-- without it, settings still work for the session and a warning is printed once.

local DataStoreService = game:GetService("DataStoreService")
local Players = game:GetService("Players")

local PlayerSettings = {}

local STORE_NAME = "PlayerSettings_v1"
local SAVE_INTERVAL = 6
local MAX_STRING = 32

export type Settings = { counterStyle: string? }

-- Allowed keys and their checks. Cosmetic values are only names here: paid styles are checked
-- against pass ownership on the client today, and must move to a server check when they ship.
local VALIDATORS: { [string]: (any) -> boolean } = {
	counterStyle = function(value: any): boolean
		return type(value) == "string" and #value <= MAX_STRING and string.match(value, "^[%w_]+$") ~= nil
	end,
}

function PlayerSettings.start(remote: RemoteEvent)
	local store: DataStore? = nil
	local ok, result = pcall(function()
		return DataStoreService:GetDataStore(STORE_NAME)
	end)
	if ok then
		store = result
	else
		warn(`[settings] DataStore unavailable, settings last this session only: {result}`)
	end

	local settings: { [Player]: Settings } = {}
	local dirty: { [Player]: boolean } = {}
	local lastSave: { [Player]: number } = {}
	local warned = false

	local function key(player: Player): string
		return `u_{player.UserId}`
	end

	local function save(player: Player)
		local data = settings[player]
		if not store or not data or not dirty[player] then
			return
		end
		dirty[player] = nil
		lastSave[player] = os.clock()
		local saved, err = pcall(function()
			(store :: DataStore):SetAsync(key(player), data, { player.UserId })
		end)
		if not saved and not warned then
			warned = true
			warn(`[settings] save failed (settings last this session only): {err}`)
		end
	end

	local function load(player: Player)
		local data: Settings = {}
		if store then
			local loaded, value = pcall(function()
				return (store :: DataStore):GetAsync(key(player))
			end)
			if loaded and type(value) == "table" then
				for k, check in VALIDATORS do
					if check(value[k]) then
						(data :: any)[k] = value[k]
					end
				end
			elseif not loaded and not warned then
				warned = true
				warn(`[settings] load failed (settings last this session only): {value}`)
			end
		end
		if player.Parent then
			settings[player] = data
			remote:FireClient(player, data)
		end
	end

	remote.OnServerEvent:Connect(function(player: Player, k: unknown, value: unknown)
		local data = settings[player]
		if not data or typeof(k) ~= "string" then
			return
		end
		local check = VALIDATORS[k :: string]
		if not check or not check(value) then
			return
		end
		(data :: any)[k] = value
		dirty[player] = true
		if os.clock() - (lastSave[player] or 0) >= SAVE_INTERVAL then
			task.spawn(save, player)
		else
			task.delay(SAVE_INTERVAL, function()
				if player.Parent then
					save(player)
				end
			end)
		end
	end)

	Players.PlayerAdded:Connect(function(player)
		task.spawn(load, player)
	end)
	for _, player in Players:GetPlayers() do
		task.spawn(load, player)
	end
	Players.PlayerRemoving:Connect(function(player)
		save(player)
		settings[player] = nil
		dirty[player] = nil
		lastSave[player] = nil
	end)
	game:BindToClose(function()
		for player in settings do
			save(player)
		end
	end)
end

return PlayerSettings
