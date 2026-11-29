--!strict
-- Unit miniatures (docs/design/19-ground-view.md). Each counter group gets a small squad built
-- from its division template: one fire team per brigade (riflemen, tanks, trucks, field guns), so
-- an armored division looks different from an infantry one. Squads in battle face the enemy and
-- fight: rifle flashes and tracers, tank and gun blasts, shell bursts on the other side, smoke.
--
-- Purely cosmetic and client-only: nothing is replicated, the server never sees it, and it costs
-- the same with 2 or 20+ players. Squads exist only near the camera (Config.Ground.ModelRadius,
-- at most MAX_SQUADS), effects come from a reused pool with a hard cap, and nothing runs while
-- the map is zoomed out. Shown in the ground view and at the map's tactical zoom.
-- Placeholder art built from plain parts: real models can replace the builders later.

local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared.Config)
local Schema = require(Shared.Schema)
local MapContext = require(script.Parent.MapContext)
local UnitCounters = require(script.Parent.UnitCounters)

export type UnitModels = {
	setVisible: (self: UnitModels, visible: boolean) -> (), -- ground view on or off
	setZoomVisible: (self: UnitModels, visible: boolean) -> (), -- map camera at tactical zoom
}

local UnitModels = {}

local DARK = Color3.fromRGB(40, 38, 34)
local SKIN = Color3.fromRGB(205, 170, 140)
local SNOW = Color3.fromRGB(235, 235, 240)
local FLASH = Color3.fromRGB(255, 214, 120)
local TRACER = Color3.fromRGB(255, 236, 170)
local BLAST = Color3.fromRGB(255, 150, 60)
local SMOKE = Color3.fromRGB(120, 116, 110)
local DUST = Color3.fromRGB(110, 92, 70)

local SLOT = 4.2 -- studs between fire teams in the line
local ROW = 6 -- studs between the squads of a stack
local MAX_SQUADS = 60
local MAX_EFFECTS = 160
local MAX_ROWS = 2 -- squads shown per counter group (more divisions just add a row)
local STACK_GAP = 24 -- studs between squads of different groups on the same spot

local template = Instance.new("Part")
template.Anchored = true
template.CanCollide = false
template.CanQuery = false
template.CanTouch = false
template.CastShadow = true
template.Material = Enum.Material.SmoothPlastic
template.TopSurface = Enum.SurfaceType.Smooth
template.BottomSurface = Enum.SurfaceType.Smooth

type ShooterKind = "rifle" | "tank" | "gun"
type Shooter = {
	kind: ShooterKind,
	muzzle: Vector3, -- model space
	nextShot: number,
}
type Squad = {
	model: Model,
	shooters: { Shooter },
	at: Vector3?, -- last pivot position, to skip unchanged pivots
	look: Vector3?,
}

-- Add a part to `model` at `offset` (model space, y up, -z forward).
local function part(model: Model, size: Vector3, offset: Vector3, color: Color3, shape: Enum.PartType?): Part
	local p = template:Clone()
	p.Size = size
	p.Color = color
	if shape then
		p.Shape = shape
	end
	p.CFrame = CFrame.new(offset)
	p.Parent = model
	return p
end

-- Imported soldier art (AI pilot, issue #33): a Model or MeshPart named AIRifleman directly inside
-- ReplicatedStorage.UnitArt (added in Studio with the 3D Importer; see assets/models/ai/README.md).
-- Direct children only: the importer names the MeshPart inside the model AIRifleman too, so a
-- recursive search would still find it after the model is renamed to switch the art off.
-- When it is there, every rifleman uses it; otherwise the plain-part soldier below is built.
local SOLDIER_HEIGHT = 3.2 -- studs, same as the part soldier (helmet top)
local soldierArt: Model? = nil
local soldierArtChecked = false

local function getSoldierArt(): Model?
	if soldierArtChecked then
		return soldierArt
	end
	soldierArtChecked = true
	local unitArt = ReplicatedStorage:FindFirstChild("UnitArt")
	local found = unitArt and unitArt:FindFirstChild("AIRifleman")
	if not found then
		return nil
	end
	local art: Model
	if found:IsA("Model") then
		art = found:Clone()
	elseif found:IsA("BasePart") then
		art = Instance.new("Model")
		found:Clone().Parent = art
	else
		return nil
	end
	for _, d in art:GetDescendants() do
		if d:IsA("BasePart") then
			d.Anchored = true
			d.CanCollide = false
			d.CanQuery = false
			d.CanTouch = false
		elseif d:IsA("LuaSourceContainer") or d:IsA("Bone") then
			d:Destroy()
		end
	end
	local _, size = art:GetBoundingBox()
	if size.Y <= 0 then
		return nil
	end
	art:ScaleTo(art:GetScale() * SOLDIER_HEIGHT / size.Y)
	-- The imported soldier faces +Z (glTF front); squads face -Z like the part soldier's rifle,
	-- so turn it round (playtest #32 round 9: the AI riflemen stood with their backs to the enemy).
	art:PivotTo(art:GetPivot() * CFrame.Angles(0, math.pi, 0))
	-- Feet at y = 0, centred on x/z, so a clone only needs TranslateBy.
	local cf, scaled = art:GetBoundingBox()
	art:TranslateBy(Vector3.new(-cf.Position.X, scaled.Y / 2 - cf.Position.Y, -cf.Position.Z))
	soldierArt = art
	return art
end

local function soldier(
	model: Model,
	shooters: { Shooter },
	x: number,
	z: number,
	uniform: Color3,
	cap: Color3?
)
	local art = getSoldierArt()
	if art then
		local s = art:Clone()
		s:TranslateBy(Vector3.new(x, 0, z))
		s.Parent = model
		table.insert(shooters, { kind = "rifle", muzzle = Vector3.new(x + 0.5, 1.7, z - 1.25), nextShot = 0 })
		return
	end
	part(model, Vector3.new(0.9, 1.6, 0.6), Vector3.new(x, 1.5, z), uniform) -- body
	part(model, Vector3.new(0.35, 0.8, 0.35), Vector3.new(x - 0.25, 0.4, z), DARK) -- legs
	part(model, Vector3.new(0.35, 0.8, 0.35), Vector3.new(x + 0.25, 0.4, z), DARK)
	part(model, Vector3.new(0.7, 0.7, 0.7), Vector3.new(x, 2.65, z), SKIN, Enum.PartType.Ball)
	part(model, Vector3.new(0.85, 0.3, 0.85), Vector3.new(x, 3.0, z), cap or uniform) -- helmet
	part(model, Vector3.new(0.15, 0.15, 1.6), Vector3.new(x + 0.5, 1.7, z - 0.4), DARK) -- rifle
	table.insert(shooters, { kind = "rifle", muzzle = Vector3.new(x + 0.5, 1.7, z - 1.25), nextShot = 0 })
end

local function tank(model: Model, shooters: { Shooter }, x: number, z: number, color: Color3)
	part(model, Vector3.new(2.6, 1.0, 4.2), Vector3.new(x, 0.9, z), color) -- hull
	part(model, Vector3.new(0.6, 0.9, 4.4), Vector3.new(x - 1.3, 0.5, z), DARK) -- tracks
	part(model, Vector3.new(0.6, 0.9, 4.4), Vector3.new(x + 1.3, 0.5, z), DARK)
	part(model, Vector3.new(1.7, 0.8, 1.8), Vector3.new(x, 1.8, z + 0.3), color) -- turret
	part(model, Vector3.new(0.25, 0.25, 2.4), Vector3.new(x, 1.85, z - 1.6), DARK) -- gun
	table.insert(shooters, { kind = "tank", muzzle = Vector3.new(x, 1.85, z - 2.85), nextShot = 0 })
end

local function truck(model: Model, x: number, z: number, color: Color3, tracked: boolean?)
	part(model, Vector3.new(1.9, 1.4, 2.4), Vector3.new(x, 1.35, z + 0.7), color) -- cargo
	part(model, Vector3.new(1.9, 1.2, 1.3), Vector3.new(x, 1.25, z - 1.2), color:Lerp(DARK, 0.3)) -- cab
	if tracked then
		part(model, Vector3.new(0.4, 0.7, 2.6), Vector3.new(x - 0.95, 0.35, z + 0.7), DARK)
		part(model, Vector3.new(0.4, 0.7, 2.6), Vector3.new(x + 0.95, 0.35, z + 0.7), DARK)
	end
	local axles: { number } = if tracked then { -1.2 } else { -1.2, 1.0 }
	for _, wz in axles do
		for _, wx in { -1.0, 1.0 } do
			part(
				model,
				Vector3.new(0.35, 0.8, 0.8),
				Vector3.new(x + wx, 0.4, z + wz),
				DARK,
				Enum.PartType.Cylinder
			)
		end
	end
end

local function fieldGun(model: Model, shooters: { Shooter }, x: number, z: number, long: boolean)
	local barrel = if long then 2.6 else 1.8
	part(model, Vector3.new(1.6, 0.5, 0.4), Vector3.new(x, 0.75, z + 0.2), DARK) -- axle and shield
	part(model, Vector3.new(1.4, 0.9, 0.12), Vector3.new(x, 1.2, z - 0.1), DARK:Lerp(SMOKE, 0.3))
	part(model, Vector3.new(0.22, 0.22, barrel), Vector3.new(x, 1.15, z - barrel / 2), DARK)
	for _, wx in { -0.8, 0.8 } do
		part(
			model,
			Vector3.new(0.25, 1.0, 1.0),
			Vector3.new(x + wx, 0.5, z + 0.2),
			DARK,
			Enum.PartType.Cylinder
		)
	end
	part(model, Vector3.new(0.18, 0.18, 1.6), Vector3.new(x - 0.3, 0.35, z + 1.1), DARK) -- trail
	part(model, Vector3.new(0.18, 0.18, 1.6), Vector3.new(x + 0.3, 0.35, z + 1.1), DARK)
	table.insert(shooters, { kind = "gun", muzzle = Vector3.new(x, 1.15, z - barrel), nextShot = 0 })
end

-- One fire team for a brigade, centered at (x, z).
local function fireTeam(
	model: Model,
	shooters: { Shooter },
	brigade: string,
	x: number,
	z: number,
	color: Color3
)
	if brigade == "armor" then
		tank(model, shooters, x, z, color)
	elseif brigade == "motorized" then
		truck(model, x, z + 1.2, color)
		soldier(model, shooters, x - 0.6, z - 1.6, color)
		soldier(model, shooters, x + 0.7, z - 1.9, color)
	elseif brigade == "mechanized" then
		truck(model, x, z + 1.2, color, true)
		soldier(model, shooters, x, z - 1.8, color)
	elseif brigade == "artillery" then
		fieldGun(model, shooters, x, z, false)
		soldier(model, shooters, x + 1.3, z + 1.4, color)
	elseif brigade == "motorizedArtillery" then
		fieldGun(model, shooters, x, z - 1.0, false)
		truck(model, x, z + 2.6, color)
	elseif brigade == "antiTank" then
		fieldGun(model, shooters, x, z, true)
		soldier(model, shooters, x - 1.2, z + 1.2, color)
	elseif brigade == "mountain" then
		soldier(model, shooters, x - 0.7, z, color, SNOW)
		soldier(model, shooters, x + 0.7, z - 0.6, color, SNOW)
	else -- infantry and anything new
		soldier(model, shooters, x - 0.7, z, color)
		soldier(model, shooters, x + 0.7, z - 0.6, color)
	end
end

local function buildSquad(brigades: { string }, rows: number, color: Color3): Squad
	local model = Instance.new("Model")
	model.Name = "Squad"
	local shooters: { Shooter } = {}
	local n = #brigades
	for row = 0, rows - 1 do
		for k, brigade in brigades do
			local x = (k - (n + 1) / 2) * SLOT
			local z = row * ROW + (if k % 2 == 0 then 0.8 else 0)
			fireTeam(model, shooters, brigade, x, z, color)
		end
	end
	-- Pivot at the ground center so PivotTo places it on the map.
	model.WorldPivot = CFrame.new()
	for _, s in shooters do
		s.nextShot = os.clock() + math.random() * 1.5
	end
	return { model = model, shooters = shooters, at = nil, look = nil }
end

-- Effects pool -----------------------------------------------------------------------------------

type Effect = {
	part: Part,
	born: number,
	life: number,
	from: Vector3, -- size at birth
	to: Vector3, -- size at death
	rise: number, -- studs per second upward
	fade0: number, -- transparency at birth
}

local function newEffects(folder: Folder)
	local free: { Part } = {}
	local active: { Effect } = {}

	local function spawn(
		cframe: CFrame,
		color: Color3,
		shape: Enum.PartType,
		from: Vector3,
		to: Vector3,
		life: number,
		rise: number,
		fade0: number,
		neon: boolean
	)
		if #active >= MAX_EFFECTS then
			return
		end
		local p = table.remove(free)
		if not p then
			local made = template:Clone()
			made.CastShadow = false
			p = made
		end
		local effectPart = p :: Part
		effectPart.Shape = shape
		effectPart.Color = color
		effectPart.Material = if neon then Enum.Material.Neon else Enum.Material.SmoothPlastic
		effectPart.Size = from
		effectPart.CFrame = cframe
		effectPart.Transparency = fade0
		effectPart.Parent = folder
		table.insert(active, {
			part = effectPart,
			born = os.clock(),
			life = life,
			from = from,
			to = to,
			rise = rise,
			fade0 = fade0,
		})
	end

	local function step(dt: number)
		local now = os.clock()
		for i = #active, 1, -1 do
			local e = active[i]
			local t = (now - e.born) / e.life
			if t >= 1 then
				e.part.Parent = nil
				table.insert(free, e.part)
				active[i] = active[#active]
				active[#active] = nil
			else
				e.part.Size = e.from:Lerp(e.to, t)
				e.part.Transparency = e.fade0 + (1 - e.fade0) * t * t
				if e.rise ~= 0 then
					e.part.CFrame += Vector3.new(0, e.rise * dt, 0)
				end
			end
		end
	end

	local function clear()
		for _, e in active do
			e.part.Parent = nil
			table.insert(free, e.part)
		end
		table.clear(active)
	end

	return spawn, step, clear
end

-- Squads ---------------------------------------------------------------------------------------

function UnitModels.new(
	ctx: MapContext.MapContext,
	counters: UnitCounters.UnitCounters,
	templates: { [string]: Schema.DivisionTemplate }
): UnitModels
	local folder = Instance.new("Folder")
	folder.Name = "UnitModels"
	folder.Parent = ctx.root
	local effectsFolder = Instance.new("Folder")
	effectsFolder.Name = "BattleEffects"
	effectsFolder.Parent = ctx.root
	local spawnEffect, stepEffects, clearEffects = newEffects(effectsFolder)

	local nationColors: { Color3 } = {}
	for i, n in ctx.index.nations do
		nationColors[i] = MapContext.color3(n.color)
	end
	local brigadesOf: { [string]: { string } } = {}
	for id, t in templates do
		brigadesOf[id] = t.brigades
	end
	local centers: { Vector3 } = {}
	for id, p in ctx.index.map.provinces do
		centers[id] = ctx:toWorld(p.center[1], p.center[2], 0)
	end

	local squads: { [string]: Squad } = {}
	local ground, zoomed = false, false

	local function clear()
		for key, squad in squads do
			squad.model:Destroy()
			squads[key] = nil
		end
		clearEffects()
	end

	-- Where the camera looks on the map (y = 0).
	local function viewCenter(camera: Camera): Vector3
		local cf = camera.CFrame
		local look = cf.LookVector
		if look.Y < -0.05 then
			local hit = cf.Position + look * (cf.Position.Y / -look.Y)
			return Vector3.new(hit.X, 0, hit.Z)
		end
		return Vector3.new(cf.Position.X, 0, cf.Position.Z)
	end

	-- Fire one shot from `shooter` of a squad at `enemy`.
	local function fire(shooter: Shooter, pivot: CFrame, enemy: Vector3)
		local muzzle = pivot:PointToWorldSpace(shooter.muzzle)
		local spread = Vector3.new((math.random() - 0.5) * 8, 0, (math.random() - 0.5) * 8)
		local target = Vector3.new(enemy.X, 1.2, enemy.Z) + spread
		if shooter.kind == "rifle" then
			spawnEffect(
				CFrame.new(muzzle),
				FLASH,
				Enum.PartType.Ball,
				Vector3.one * 0.5,
				Vector3.one * 0.2,
				0.07,
				0,
				0,
				true
			)
			local length = math.min((target - muzzle).Magnitude, 10)
			local dir = (target - muzzle).Unit
			spawnEffect(
				CFrame.lookAt(muzzle + dir * (2 + length / 2), target),
				TRACER,
				Enum.PartType.Block,
				Vector3.new(0.08, 0.08, length),
				Vector3.new(0.05, 0.05, length),
				0.09,
				0,
				0.2,
				true
			)
		else
			local big = shooter.kind == "gun"
			spawnEffect(
				CFrame.new(muzzle),
				FLASH,
				Enum.PartType.Ball,
				Vector3.one * (if big then 1.6 else 1.3),
				Vector3.one * 0.4,
				0.12,
				0,
				0,
				true
			)
			spawnEffect(
				CFrame.new(muzzle),
				SMOKE,
				Enum.PartType.Ball,
				Vector3.one * 0.8,
				Vector3.one * 3.2,
				1.4,
				1.2,
				0.3,
				false
			)
			-- Shell burst where it lands, a moment later.
			local landing = Vector3.new(target.X, 0.3, target.Z)
			task.delay(0.25, function()
				spawnEffect(
					CFrame.new(landing),
					BLAST,
					Enum.PartType.Ball,
					Vector3.one * 0.6,
					Vector3.one * 3.4,
					0.35,
					0,
					0,
					true
				)
				spawnEffect(
					CFrame.new(landing),
					DUST,
					Enum.PartType.Ball,
					Vector3.one * 1.2,
					Vector3.one * 4.5,
					1.6,
					1.5,
					0.35,
					false
				)
			end)
		end
	end

	local lastSmoke = 0
	RunService.RenderStepped:Connect(function(dt: number)
		if not (ground or zoomed) then
			return
		end
		local camera = workspace.CurrentCamera
		local focus = viewCenter(camera)
		local height = camera.CFrame.Position.Y
		local radius = math.max(Config.Ground.ModelRadius, height * 1.2)
		local now = os.clock()

		-- Where each battle's attackers stand, so defenders can face them.
		local attackSum: { [number]: Vector3 } = {}
		local attackCount: { [number]: number } = {}
		for _, g in counters.groups do
			if g.battle ~= 0 and g.attacking and g.world ~= Vector3.zero then
				attackSum[g.battle] = (attackSum[g.battle] or Vector3.zero) + g.world
				attackCount[g.battle] = (attackCount[g.battle] or 0) + 1
			end
		end

		-- Nearest groups first, capped.
		local near: { { key: string, group: UnitCounters.Group, d: number } } = {}
		for key, g in counters.groups do
			if g.world ~= Vector3.zero then
				local d = (Vector3.new(g.world.X, 0, g.world.Z) - focus).Magnitude
				if d <= radius then
					table.insert(near, { key = key, group = g, d = d })
				end
			end
		end
		table.sort(near, function(a, b)
			return a.d < b.d
		end)

		-- Groups sharing a spot (several templates in one province) stand side by side.
		local stacks: { [string]: { string } } = {}
		for i, entry in near do
			if i > MAX_SQUADS then
				break
			end
			local stackKey = `{entry.group.location}:{entry.group.nextProvince}`
			stacks[stackKey] = stacks[stackKey] or {}
			table.insert(stacks[stackKey], entry.key)
		end
		local sideways: { [string]: number } = {}
		for _, keys in stacks do
			table.sort(keys)
			for i, key in keys do
				sideways[key] = (i - (#keys + 1) / 2) * STACK_GAP
			end
		end

		local seen: { [string]: boolean } = {}
		local battleFronts: { [number]: Vector3 } = {}
		for i, entry in near do
			if i > MAX_SQUADS then
				break
			end
			local key, g = entry.key, entry.group
			seen[key] = true
			local squad = squads[key]
			if not squad then
				local rows = math.min(#g.ids, MAX_ROWS)
				local made =
					buildSquad(brigadesOf[g.template] or { "infantry" }, rows, nationColors[g.nation] or DARK)
				made.model.Parent = folder
				squads[key] = made
				squad = made
			end
			local s = squad :: Squad
			local at = g.world + Vector3.new(sideways[key] or 0, 0, 0)

			-- Face the enemy in battle, otherwise where it is heading.
			local enemy: Vector3? = nil
			if g.battle ~= 0 then
				if g.attacking then
					enemy = centers[g.battle]
				elseif attackCount[g.battle] then
					enemy = attackSum[g.battle] / attackCount[g.battle]
				end
			end
			local look = enemy or (if g.facing then Vector3.new(g.facing.X, 0, g.facing.Z) else nil)
			if s.at ~= at or s.look ~= look then
				s.at, s.look = at, look
				if look and (look - at).Magnitude > 0.1 then
					s.model:PivotTo(CFrame.lookAt(at, Vector3.new(look.X, 0, look.Z)))
				else
					s.model:PivotTo(CFrame.new(at))
				end
			end

			if enemy and g.inBattle then
				local pivot = s.model:GetPivot()
				for _, shooter in s.shooters do
					if now >= shooter.nextShot then
						fire(shooter, pivot, enemy)
						local base = if shooter.kind == "rifle"
							then 0.7
							elseif shooter.kind == "tank" then 2.6
							else 3.2
						shooter.nextShot = now + base + math.random() * base * 1.2
					end
				end
				battleFronts[g.battle] = (at + enemy) / 2
			end
		end
		for key, squad in squads do
			if not seen[key] then
				squad.model:Destroy()
				squads[key] = nil
			end
		end

		-- Drifting smoke over each nearby battle.
		if now - lastSmoke > 0.5 then
			lastSmoke = now
			for _, front in battleFronts do
				local offset = Vector3.new((math.random() - 0.5) * 14, 1, (math.random() - 0.5) * 14)
				spawnEffect(
					CFrame.new(front + offset),
					SMOKE,
					Enum.PartType.Ball,
					Vector3.one * 2,
					Vector3.one * 7,
					3.5,
					1.0,
					0.45,
					false
				)
			end
		end
		stepEffects(dt)
	end)

	local self = {}
	function self.setVisible(_: UnitModels, value: boolean)
		ground = value
		if not (ground or zoomed) then
			clear()
		end
	end
	function self.setZoomVisible(_: UnitModels, value: boolean)
		zoomed = value
		if not (ground or zoomed) then
			clear()
		end
	end
	return self :: any
end

return UnitModels
