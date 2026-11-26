--!strict
-- Walking avatars for the ground view (docs/design/19-ground-view.md). The map is the floor: an
-- invisible collision slab under the whole map. Avatars spawn on request at their nation's
-- capital, never collide with each other (20+ players share a map), and never affect the
-- simulation: walking somewhere gives no information or advantage.

local Players = game:GetService("Players")
local PhysicsService = game:GetService("PhysicsService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage:WaitForChild("Shared").Config)

local Avatars = {}

local GROUP = "Avatars"
local REQUEST_INTERVAL = 1 -- seconds between avatar requests per player
local EDGE_WALL_HEIGHT = 40

export type Options = {
	widthStuds: number,
	depthStuds: number,
	spawnFor: (player: Player) -> Vector3, -- world point on the map to spawn at
}

local function setGroup(character: Model)
	for _, d in character:GetDescendants() do
		if d:IsA("BasePart") then
			d.CollisionGroup = GROUP
		end
	end
	character.DescendantAdded:Connect(function(d)
		if d:IsA("BasePart") then
			d.CollisionGroup = GROUP
		end
	end)
end

local function slab(name: string, size: Vector3, position: Vector3, parent: Instance)
	local p = Instance.new("Part")
	p.Name = name
	p.Anchored = true
	p.CanQuery = false
	p.CanTouch = false
	p.Transparency = 1
	p.Size = size
	p.Position = position
	p.Parent = parent
end

function Avatars.start(remote: RemoteEvent, options: Options)
	pcall(function()
		PhysicsService:RegisterCollisionGroup(GROUP)
	end)
	PhysicsService:CollisionGroupSetCollidable(GROUP, GROUP, false)

	-- Floor and edge walls, invisible. The map visuals sit at y = 0, the floor's top face.
	local folder = Instance.new("Folder")
	folder.Name = "Ground"
	local w, d = options.widthStuds, options.depthStuds
	slab("Floor", Vector3.new(w + 20, 2, d + 20), Vector3.new(w / 2, -1.05, d / 2), folder)
	slab(
		"WallWest",
		Vector3.new(2, EDGE_WALL_HEIGHT, d),
		Vector3.new(-1, EDGE_WALL_HEIGHT / 2, d / 2),
		folder
	)
	slab(
		"WallEast",
		Vector3.new(2, EDGE_WALL_HEIGHT, d),
		Vector3.new(w + 1, EDGE_WALL_HEIGHT / 2, d / 2),
		folder
	)
	slab(
		"WallNorth",
		Vector3.new(w, EDGE_WALL_HEIGHT, 2),
		Vector3.new(w / 2, EDGE_WALL_HEIGHT / 2, -1),
		folder
	)
	slab(
		"WallSouth",
		Vector3.new(w, EDGE_WALL_HEIGHT, 2),
		Vector3.new(w / 2, EDGE_WALL_HEIGHT / 2, d + 1),
		folder
	)
	folder.Parent = workspace

	local wants: { [Player]: boolean } = {}
	local lastRequest: { [Player]: number } = {}

	local function spawn(player: Player)
		player:LoadCharacterAsync()
		local character = player.Character
		if not character then
			return
		end
		setGroup(character)
		local humanoid = character:FindFirstChildOfClass("Humanoid")
		if humanoid then
			humanoid.WalkSpeed = Config.Ground.WalkSpeed
			humanoid.Died:Connect(function()
				task.delay(3, function()
					if wants[player] and player.Parent then
						spawn(player)
					end
				end)
			end)
		end
		character:PivotTo(CFrame.new(options.spawnFor(player) + Vector3.new(0, 4, 0)))
	end

	remote.OnServerEvent:Connect(function(player: Player, want: unknown)
		if typeof(want) ~= "boolean" or not Config.Ground.Enabled then
			return
		end
		local now = os.clock()
		if now - (lastRequest[player] or 0) < REQUEST_INTERVAL then
			return
		end
		lastRequest[player] = now
		wants[player] = want
		if want and not player.Character then
			spawn(player)
		end
		-- Leaving the ground view keeps the avatar standing where it is; others still see it.
	end)

	Players.PlayerRemoving:Connect(function(player)
		wants[player] = nil
		lastRequest[player] = nil
	end)
end

return Avatars
