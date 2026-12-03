--!strict
-- Tight 3-mesh WW2 Unit Mini-Dioramas (docs/design/20-hoi4-map-and-models.md#23).
-- Replaces wide multi-row primitive lines (~20 studs, ~3,000+ parts) with cohesive <= 5.5 x 4.5
-- stud Blender low-poly mini-dioramas (<= 3 unit meshes per stack, <= 180 instanced MeshParts total),
-- anchored on land-verified ProvinceLayout.unitSlots flush with 3D terrain (ctx:groundY).
-- Features: rotating tank turrets, muzzle flashes & tracers, shell craters, and cosmetic skin hooks.

local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared.Config)
local Schema = require(Shared.Schema)
local KitRegistry = require(script.Parent.KitRegistry)
local MapContext = require(script.Parent.MapContext)
local ProvinceLayout = require(script.Parent.ProvinceLayout)
local UnitCounters = require(script.Parent.UnitCounters)

export type UnitModels = {
	setVisible: (self: UnitModels, visible: boolean) -> (), -- ground view on or off
	setZoomVisible: (self: UnitModels, visible: boolean) -> (), -- map camera at tactical zoom
	setNationSkin: (self: UnitModels, nation: number, skinId: string?) -> (), -- cosmetic skin hook
}

local UnitModels = {}

local DARK = Color3.fromRGB(40, 38, 34)
local SNOW = Color3.fromRGB(220, 224, 232)
local FLASH = Color3.fromRGB(255, 214, 120)
local TRACER = Color3.fromRGB(255, 236, 170)
local BLAST = Color3.fromRGB(255, 150, 60)
local FIRE = Color3.fromRGB(255, 120, 38)
local SMOKE = Color3.fromRGB(115, 112, 108)
local DUST = Color3.fromRGB(108, 90, 68)
local CRATER = Color3.fromRGB(44, 38, 34)

local MAX_SQUADS = 60
local MAX_EFFECTS = 160
local MAX_CRATERS = 36

local fallbackTemplate = Instance.new("Part")
fallbackTemplate.Anchored = true
fallbackTemplate.CanCollide = false
fallbackTemplate.CanQuery = false
fallbackTemplate.CanTouch = false
fallbackTemplate.CastShadow = true
fallbackTemplate.Material = Enum.Material.SmoothPlastic
fallbackTemplate.TopSurface = Enum.SurfaceType.Smooth
fallbackTemplate.BottomSurface = Enum.SurfaceType.Smooth

type ShooterKind = "rifle" | "tank" | "gun"
type Shooter = {
	kind: ShooterKind,
	muzzle: Vector3, -- model space
	nextShot: number,
}
type Squad = {
	model: Model,
	shooters: { Shooter },
	turret: BasePart?,
	turretPivot: Vector3?, -- model space pivot of tank turret
	at: Vector3?,
	look: Vector3?,
}

-- Place a Blender kit MeshPart (with simple primitive fallback if Mesh APIs are disabled).
local UNIT_SCALE = 1.35
-- Imported soldier art (AI pilot, issue #33): a Model or MeshPart named AIRifleman directly inside
-- ReplicatedStorage.UnitArt (added in Studio with the 3D Importer; see assets/models/ai/README.md).
-- Direct children only: the importer names the MeshPart inside the model AIRifleman too, so a
-- recursive search would still find it after the model is renamed to switch the art off.
-- When it is there, every kit rifleman uses it instead of the unit_infantry kit mesh.
local SOLDIER_HEIGHT = 2.2 -- studs before UNIT_SCALE, the kit infantry height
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
	art:ScaleTo(art:GetScale() * SOLDIER_HEIGHT * UNIT_SCALE / size.Y)
	-- The imported soldier faces +Z (glTF front); squads face -Z, so turn it round
	-- (playtest #32 round 9: the AI riflemen stood with their backs to the enemy).
	art:PivotTo(art:GetPivot() * CFrame.Angles(0, math.pi, 0))
	-- Feet at y = 0, centred on x/z.
	local cf, scaled = art:GetBoundingBox()
	art:TranslateBy(Vector3.new(-cf.Position.X, scaled.Y / 2 - cf.Position.Y, -cf.Position.Z))
	art.WorldPivot = CFrame.new()
	soldierArt = art
	return art
end

local function placeKitMesh(
	model: Model,
	meshId: string,
	skinId: string?,
	offset: Vector3,
	color: Color3,
	fallbackSize: Vector3,
	yaw: number?
): BasePart
	local art = if meshId == "unit_infantry" then getSoldierArt() else nil
	if art then
		local s = art:Clone()
		s:PivotTo(CFrame.new(offset * UNIT_SCALE) * CFrame.Angles(0, yaw or 0, 0))
		s.Parent = model
		return s.PrimaryPart or s:FindFirstChildWhichIsA("BasePart", true) :: BasePart
	end
	local mp = KitRegistry.get(meshId, skinId, color)
	if mp then
		mp.Size *= UNIT_SCALE
		mp.PivotOffset = CFrame.new(mp.PivotOffset.Position * UNIT_SCALE)
		local cf = CFrame.new(offset * UNIT_SCALE) * CFrame.Angles(0, yaw or 0, 0)
		mp:PivotTo(cf)
		mp.Parent = model
		return mp
	end
	local p = fallbackTemplate:Clone()
	p.Size = fallbackSize * UNIT_SCALE
	p.Color = color
	p.CFrame = CFrame.new(offset * UNIT_SCALE + Vector3.new(0, p.Size.Y * 0.5, 0))
		* CFrame.Angles(0, yaw or 0, 0)
	p.Parent = model
	return p
end

-- Determine diorama archetype from division brigades.
local function archetypeOf(brigades: { string }): string
	local hasArmor, hasMech, hasMoto, hasArty, hasAT, hasMtn = false, false, false, false, false, false
	for _, b in brigades do
		if b == "armor" then
			hasArmor = true
		elseif b == "mechanized" then
			hasMech = true
		elseif b == "motorized" then
			hasMoto = true
		elseif b == "artillery" or b == "motorizedArtillery" then
			hasArty = true
		elseif b == "antiTank" then
			hasAT = true
		elseif b == "mountain" then
			hasMtn = true
		end
	end
	if hasArmor then
		return "armor"
	elseif hasMech then
		return "mechanized"
	elseif hasMoto then
		return "motorized"
	elseif hasArty or hasAT then
		return "artillery"
	elseif hasMtn then
		return "mountain"
	end
	return "infantry"
end

-- Build a tight <= 5.5 x 4.5 stud, max 3-unit mini-diorama (Section 2.3.1).
local function buildDiorama(archetype: string, color: Color3, skinId: string?): Squad
	local model = Instance.new("Model")
	model.Name = `Diorama_{archetype}`
	local shooters: { Shooter } = {}
	local turret: BasePart? = nil
	local turretPivot: Vector3? = nil

	local function addRifleman(x: number, z: number, tint: Color3, yaw: number?)
		placeKitMesh(
			model,
			"unit_infantry",
			skinId,
			Vector3.new(x, 0, z),
			tint,
			Vector3.new(0.8, 2.2, 0.8),
			yaw
		)
		table.insert(shooters, {
			kind = "rifle",
			muzzle = Vector3.new(x + 0.28, 1.55, z - 0.95) * UNIT_SCALE,
			nextShot = 0,
		})
	end

	if archetype == "armor" then
		-- 1 centerpiece medium tank at (0, -0.25) + 2 escort riflemen at (-1.85, 0.95) & (1.85, 0.85)
		placeKitMesh(
			model,
			"unit_tank_hull",
			skinId,
			Vector3.new(0, 0, -0.25),
			color,
			Vector3.new(2.0, 1.05, 3.5)
		)
		local rawPivot = Vector3.new(0, 1.05, -0.10)
		turretPivot = rawPivot * UNIT_SCALE
		turret = placeKitMesh(model, "unit_tank_turret", skinId, rawPivot, color, Vector3.new(1.2, 0.55, 2.2))
		table.insert(
			shooters,
			{ kind = "tank", muzzle = Vector3.new(0, 1.33, -2.55) * UNIT_SCALE, nextShot = 0 }
		)
		addRifleman(-1.85, 0.95, color, 0.12)
		addRifleman(1.85, 0.85, color, -0.10)
	elseif archetype == "motorized" or archetype == "mechanized" then
		-- 1 truck or halftrack at (-0.95, 0.65) + 2 riflemen at (1.05, -0.55) & (1.65, 0.75)
		local vehId = if archetype == "mechanized" then "unit_halftrack" else "unit_truck"
		placeKitMesh(model, vehId, skinId, Vector3.new(-0.95, 0, 0.65), color, Vector3.new(1.5, 1.65, 3.1))
		addRifleman(1.05, -0.55, color, 0.08)
		addRifleman(1.65, 0.75, color, -0.12)
	elseif archetype == "artillery" then
		-- 1 field gun at (0, -0.3) + 2 crewmen at (-1.35, 0.85) & (1.25, 0.85)
		placeKitMesh(
			model,
			"unit_field_gun",
			skinId,
			Vector3.new(0, 0, -0.3),
			color,
			Vector3.new(1.5, 1.15, 2.6)
		)
		table.insert(shooters, { kind = "gun", muzzle = Vector3.new(0, 0.85, -1.85), nextShot = 0 })
		addRifleman(-1.35, 0.85, color, 0.18)
		addRifleman(1.25, 0.85, color, -0.18)
	else
		-- infantry / mountain: 3 soldiers in a tight V-wedge
		local tint = if archetype == "mountain" then color:Lerp(SNOW, 0.35) else color
		addRifleman(0, -0.8, tint, 0)
		addRifleman(-1.35, 0.65, tint, 0.12)
		addRifleman(1.35, 0.55, tint, -0.12)
	end

	model.WorldPivot = CFrame.new()
	for _, s in shooters do
		s.nextShot = os.clock() + math.random() * 1.5
	end
	return {
		model = model,
		shooters = shooters,
		turret = turret,
		turretPivot = turretPivot,
		at = nil,
		look = nil,
	}
end

-- Effects pool -----------------------------------------------------------------------------------

type Effect = {
	part: Part,
	born: number,
	life: number,
	from: Vector3,
	to: Vector3,
	rise: number,
	fade0: number,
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
			local made = fallbackTemplate:Clone()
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
		local i = 1
		while i <= #active do
			local e = active[i]
			local t = (now - e.born) / e.life
			if t >= 1 then
				e.part.Parent = nil
				table.insert(free, e.part)
				active[i] = active[#active]
				table.remove(active)
			else
				e.part.Size = e.from:Lerp(e.to, t)
				e.part.Transparency = e.fade0 + (1 - e.fade0) * t
				if e.rise ~= 0 then
					e.part.CFrame += Vector3.new(0, e.rise * dt, 0)
				end
				i += 1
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

local function viewCenter(camera: Camera): Vector3
	local pos = camera.CFrame.Position
	local look = camera.CFrame.LookVector
	if look.Y < -0.05 then
		local t = math.min(-pos.Y / look.Y, 1500)
		local hit = pos + look * t
		return Vector3.new(hit.X, 0, hit.Z)
	end
	return Vector3.new(pos.X, 0, pos.Z)
end

function UnitModels.new(
	ctx: MapContext.MapContext,
	counters: UnitCounters.UnitCounters,
	templates: { [string]: Schema.DivisionTemplate }
): UnitModels
	local folder = Instance.new("Folder")
	folder.Name = "UnitModels"
	folder.Parent = ctx.root

	local archetypes: { [string]: string } = {}
	for id, tmpl in templates do
		archetypes[id] = archetypeOf(tmpl.brigades)
	end
	local nationColors: { Color3 } = {}
	for i, n in ctx.index.nations do
		nationColors[i] = MapContext.color3(n.color)
	end
	local nationSkins: { [number]: string } = {}

	local squads: { [string]: Squad } = {}
	local craters: { [number]: { Part } } = {} -- battle province -> dark shell-crater discs
	local craterCount = 0
	local spawnEffect, stepEffects, clearEffects = newEffects(folder)
	local ground, zoomed = false, false

	local function clearCraters()
		for _, list in craters do
			for _, p in list do
				p:Destroy()
			end
		end
		table.clear(craters)
		craterCount = 0
	end

	local function clear()
		for _, s in squads do
			s.model:Destroy()
		end
		table.clear(squads)
		clearCraters()
		clearEffects()
	end

	local function fire(shooter: Shooter, pivot: CFrame, enemy: Vector3)
		local muzzle = pivot:PointToWorldSpace(shooter.muzzle)
		local spread = if shooter.kind == "rifle" then 4 else 6
		local target = Vector3.new(
			enemy.X + (math.random() - 0.5) * spread,
			enemy.Y + 0.9,
			enemy.Z + (math.random() - 0.5) * spread
		)
		local span = target - muzzle
		local dist = span.Magnitude
		if dist < 1 then
			return
		end
		if shooter.kind == "rifle" then
			spawnEffect(
				CFrame.new(muzzle),
				FLASH,
				Enum.PartType.Ball,
				Vector3.one * 0.45,
				Vector3.one * 0.1,
				0.07,
				0,
				0,
				true
			)
			local beam = math.min(dist * 0.6, 22)
			local mid = muzzle + span.Unit * (dist * (0.2 + math.random() * 0.5))
			spawnEffect(
				CFrame.lookAt(mid, target),
				TRACER,
				Enum.PartType.Block,
				Vector3.new(0.11, 0.11, beam),
				Vector3.new(0.05, 0.05, beam),
				0.10,
				0,
				0.1,
				true
			)
		else
			spawnEffect(
				CFrame.new(muzzle),
				BLAST,
				Enum.PartType.Ball,
				Vector3.one * 1.1,
				Vector3.one * 2.0,
				0.14,
				0,
				0,
				true
			)
			spawnEffect(
				CFrame.new(muzzle),
				SMOKE,
				Enum.PartType.Ball,
				Vector3.one * 0.7,
				Vector3.one * 2.8,
				1.3,
				1.1,
				0.3,
				false
			)
			local landY = ctx:groundY(target.X, target.Z)
			local landing = Vector3.new(target.X, landY + 0.3, target.Z)
			task.delay(0.25, function()
				spawnEffect(
					CFrame.new(landing),
					BLAST,
					Enum.PartType.Ball,
					Vector3.one * 0.6,
					Vector3.one * 3.0,
					0.32,
					0,
					0,
					true
				)
				spawnEffect(
					CFrame.new(landing),
					DUST,
					Enum.PartType.Ball,
					Vector3.one * 1.1,
					Vector3.one * 4.0,
					1.5,
					1.4,
					0.35,
					false
				)
			end)
		end
	end

	local function ensureBattleCraters(battleProv: number, front: Vector3)
		if craters[battleProv] or craterCount >= MAX_CRATERS then
			return
		end
		local list: { Part } = {}
		for k = 1, 3 do
			local angle = (battleProv * 1.7 + k * 2.1) % (math.pi * 2)
			local r = 2.5 + k * 1.6
			local cx = front.X + math.cos(angle) * r
			local cz = front.Z + math.sin(angle) * r
			local cy = ctx:groundY(cx, cz)
			local disc = fallbackTemplate:Clone()
			disc.Name = `Crater_{battleProv}_{k}`
			disc.Shape = Enum.PartType.Cylinder
			disc.CastShadow = false
			disc.Color = CRATER
			local rad = 1.6 + (k % 2) * 0.9
			disc.Size = Vector3.new(0.14, rad, rad)
			disc.CFrame = CFrame.new(cx, cy + 0.06, cz) * CFrame.Angles(0, 0, math.pi / 2)
			disc.Parent = folder
			table.insert(list, disc)
			craterCount += 1
		end
		craters[battleProv] = list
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

		local attackSum: { [number]: Vector3 } = {}
		local attackCount: { [number]: number } = {}
		for _, g in counters.groups do
			if g.battle ~= 0 and g.attacking and g.world ~= Vector3.zero then
				attackSum[g.battle] = (attackSum[g.battle] or Vector3.zero) + g.world
				attackCount[g.battle] = (attackCount[g.battle] or 0) + 1
			end
		end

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

		local stacks: { [string]: { string } } = {}
		for i, entry in near do
			if i > MAX_SQUADS then
				break
			end
			local stackKey = `{entry.group.location}:{entry.group.nextProvince}`
			stacks[stackKey] = stacks[stackKey] or {}
			table.insert(stacks[stackKey], entry.key)
		end
		local slotIndexByKey: { [string]: number } = {}
		for _, keys in stacks do
			table.sort(keys)
			for i, key in keys do
				slotIndexByKey[key] = i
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
				local arch = archetypes[g.template] or "infantry"
				local made = buildDiorama(arch, nationColors[g.nation] or DARK, nationSkins[g.nation])
				made.model.Parent = folder
				squads[key] = made
				squad = made
			end
			local s = squad :: Squad
			local at: Vector3
			if g.nextProvince == 0 then
				local layout = ProvinceLayout.get(ctx, g.location)
				local slots = layout.unitSlots
				local idx = slotIndexByKey[key] or 1
				if #slots > 0 then
					local chosen = slots[((idx - 1) % #slots) + 1]
					at = Vector3.new(chosen.X, ctx:groundY(chosen.X, chosen.Z), chosen.Z)
				else
					at = Vector3.new(
						layout.anchor.X,
						ctx:groundY(layout.anchor.X, layout.anchor.Z),
						layout.anchor.Z
					)
				end
			else
				at = Vector3.new(g.world.X, ctx:groundY(g.world.X, g.world.Z), g.world.Z)
			end

			local enemy: Vector3? = nil
			if g.battle ~= 0 then
				if g.attacking then
					local bAnchor = ProvinceLayout.get(ctx, g.battle).anchor
					enemy = Vector3.new(bAnchor.X, ctx:groundY(bAnchor.X, bAnchor.Z), bAnchor.Z)
				elseif attackCount[g.battle] then
					local avg = attackSum[g.battle] / attackCount[g.battle]
					enemy = Vector3.new(avg.X, ctx:groundY(avg.X, avg.Z), avg.Z)
				end
			end
			local look = enemy or (if g.facing then Vector3.new(g.facing.X, at.Y, g.facing.Z) else nil)
			if s.at ~= at or s.look ~= look then
				s.at, s.look = at, look
				if look and (look - at).Magnitude > 0.1 then
					s.model:PivotTo(CFrame.lookAt(at, Vector3.new(look.X, at.Y, look.Z)))
				else
					s.model:PivotTo(CFrame.new(at))
				end
			end

			-- Rotate tank turret toward the enemy in battle (with subtle scanning sway).
			if s.turret and s.turretPivot and enemy and g.inBattle then
				local worldPivot = s.model:GetPivot():PointToWorldSpace(s.turretPivot)
				local aimTarget = Vector3.new(enemy.X, worldPivot.Y, enemy.Z)
				if (aimTarget - worldPivot).Magnitude > 0.2 then
					local sway = math.sin(now * 1.4 + i) * 0.08
					s.turret:PivotTo(CFrame.lookAt(worldPivot, aimTarget) * CFrame.Angles(0, sway, 0))
				end
			end

			if enemy and g.inBattle then
				local pivot = s.model:GetPivot()
				for _, shooter in s.shooters do
					if now >= shooter.nextShot then
						fire(shooter, pivot, enemy)
						local base = if shooter.kind == "rifle"
							then 0.7
							elseif shooter.kind == "tank" then 2.4
							else 3.0
						shooter.nextShot = now + base + math.random() * base * 1.1
					end
				end
				battleFronts[g.battle] = (at + enemy) * 0.5
			end
		end

		for key, squad in squads do
			if not seen[key] then
				squad.model:Destroy()
				squads[key] = nil
			end
		end

		-- Active Battle Scars: craters, flickering orange fire glow, and rising war smoke.
		for bProv, list in craters do
			if not battleFronts[bProv] then
				for _, p in list do
					p:Destroy()
				end
				craterCount -= #list
				craters[bProv] = nil
			end
		end
		if now - lastSmoke > 0.45 then
			lastSmoke = now
			for bProv, front in battleFronts do
				ensureBattleCraters(bProv, front)
				local fx = front.X + (math.random() - 0.5) * 10
				local fz = front.Z + (math.random() - 0.5) * 10
				local fy = ctx:groundY(fx, fz)
				spawnEffect(
					CFrame.new(fx, fy + 1.0, fz),
					SMOKE,
					Enum.PartType.Ball,
					Vector3.one * 1.6,
					Vector3.one * 5.8,
					3.4,
					1.1,
					0.45,
					false
				)
				-- Flickering battle fire glow on nearby town/battleground.
				if math.random() < 0.45 then
					spawnEffect(
						CFrame.new(fx, fy + 0.5, fz),
						FIRE,
						Enum.PartType.Ball,
						Vector3.one * 0.9,
						Vector3.one * 1.8,
						0.35,
						0.6,
						0.15,
						true
					)
				end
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
	function self.setNationSkin(_: UnitModels, nation: number, skinId: string?)
		nationSkins[nation] = skinId or "default"
		-- Rebuild squads for that nation on next frame.
		for key, s in squads do
			local g = counters.groups[key]
			if g and g.nation == nation then
				s.model:Destroy()
				squads[key] = nil
			end
		end
	end
	return self :: any
end

return UnitModels
