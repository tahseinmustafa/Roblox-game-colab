--!strict
-- Walking avatars for the ground view (docs/design/19-ground-view.md). The map is the floor: an
-- invisible collision slab under the whole map. Avatars spawn on request where the player's map
-- camera looks (else at their nation's capital), never collide with each other (20+ players share a map), and never affect the
-- simulation: walking somewhere gives no information or advantage.

local Players = game:GetService("Players")
local PhysicsService = game:GetService("PhysicsService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage:WaitForChild("Shared").Config)

local Avatars = {}

local GROUP = "Avatars"
local REQUEST_INTERVAL = 1 -- seconds between avatar requests per player
local MAX_PART = 2048 -- largest part size per axis (BasePart.Size)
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
	-- Parts are at most 2048 studs per side, so big maps get the floor and walls in pieces.
	-- box(name, x0, z0, x1, z1, y, height): a slab covering [x0, x1] x [z0, z1].
	local function box(name: string, x0: number, z0: number, x1: number, z1: number, y: number, h: number)
		local nx, nz = math.ceil((x1 - x0) / MAX_PART), math.ceil((z1 - z0) / MAX_PART)
		local sx, sz = (x1 - x0) / nx, (z1 - z0) / nz
		for i = 0, nx - 1 do
			for j = 0, nz - 1 do
				slab(
					if nx * nz == 1 then name else `{name}_{i}_{j}`,
					Vector3.new(sx, h, sz),
					Vector3.new(x0 + (i + 0.5) * sx, y, z0 + (j + 0.5) * sz),
					folder
				)
			end
		end
	end
	box("Floor", -10, -10, w + 10, d + 10, -1.05, 2)
	box("WallWest", -2, 0, 0, d, EDGE_WALL_HEIGHT / 2, EDGE_WALL_HEIGHT)
	box("WallEast", w, 0, w + 2, d, EDGE_WALL_HEIGHT / 2, EDGE_WALL_HEIGHT)
	box("WallNorth", 0, -2, w, 0, EDGE_WALL_HEIGHT / 2, EDGE_WALL_HEIGHT)
	box("WallSouth", 0, d, w, d + 2, EDGE_WALL_HEIGHT / 2, EDGE_WALL_HEIGHT)
	folder.Parent = workspace

	local wants: { [Player]: boolean } = {}
	local lastRequest: { [Player]: number } = {}

	-- Where the client asked to walk (its map camera focus), if on the map. The first Walk spawns
	-- the character here: a client-side move raced this spawn and lost (playtest #32 round 8, H25).
	local requestedAt: { [Player]: Vector3 } = {}

	local function spawnPoint(player: Player): Vector3
		return requestedAt[player] or options.spawnFor(player)
	end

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
		character:PivotTo(CFrame.new(spawnPoint(player) + Vector3.new(0, 4, 0)))
	end

	remote.OnServerEvent:Connect(function(player: Player, want: unknown, at: unknown)
		if typeof(want) ~= "boolean" or not Config.Ground.Enabled then
			return
		end
		-- Walking gives no advantage, so any point on the map is fine; anything else is ignored.
		if typeof(at) == "Vector2" and at.X >= 0 and at.X <= w and at.Y >= 0 and at.Y <= d then
			requestedAt[player] = Vector3.new(at.X, 0, at.Y)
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
		requestedAt[player] = nil
	end)
end

return Avatars
