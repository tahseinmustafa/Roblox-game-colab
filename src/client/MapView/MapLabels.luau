--!strict
-- On-map HOI4 country typography and city labels (docs/design/20-hoi4-map-and-models.md#15).
-- * Country names: largest contiguous controlled landmass centroid, 2x2 covariance principal axis
--   angle clamped to [-55, +55] deg, spaced uppercase ink text, fading out below 340 studs.
--   Automatically recomputed (debounced 0.5 s) as borders shift.
-- * City labels: ★ Capital badge + bold label and • dot + label for VP >= 5 cities below 550 studs,
--   offset cleanly below city centers so unit counters never overlap text.

local RunService = game:GetService("RunService")

local MapContext = require(script.Parent.MapContext)

export type MapLabels = {
	destroy: (self: MapLabels) -> (),
}

type CountryEntry = {
	nation: number,
	text: string,
	worldPos: Vector3,
	angleDeg: number,
	spanStuds: number,
	label: TextLabel,
}

type CityEntry = {
	id: number,
	isCapital: boolean,
	worldPos: Vector3,
	label: TextLabel,
}

local MapLabels = {}

local COUNTRY_FADE_MIN = 340 -- studs: country names fade out below this camera height
local COUNTRY_FADE_MAX = 560 -- studs: country names at full opacity above this height
local CITY_SHOW_BELOW = 550 -- studs: city dots & names visible below this height
local CITY_FADE_BAND = 120 -- smooth fade-in band below CITY_SHOW_BELOW
local MAX_ANGLE_DEG = 55
local RECOMPUTE_DEBOUNCE = 0.5
local STEP_NAME = "MapLabelsPlace"

local function spacedUpper(name: string): string
	local up = string.upper(name)
	local out = table.create(#up)
	for i = 1, #up do
		local ch = string.sub(up, i, i)
		out[i] = if ch == " " then "  " else ch
	end
	return table.concat(out, " ")
end

function MapLabels.new(ctx: MapContext.MapContext, parent: Instance): MapLabels
	local index = ctx.index
	local provinces = ctx.map.provinces
	local neighbors = index.neighbors
	local nations = index.nations
	local spp = ctx.studsPerPixel

	local gui = Instance.new("ScreenGui")
	gui.Name = "MapLabels"
	gui.IgnoreGuiInset = true
	gui.ResetOnSpawn = false
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	-- Above FlatMap (-4), under BattlePlans (-3), UnitCounters (-2), BattleMarkers (-1).
	gui.DisplayOrder = -3
	gui.Parent = parent

	local countryEntries: { CountryEntry } = {}
	local cityEntries: { CityEntry } = {}

	local function makeCountryLabel(text: string): TextLabel
		local lbl = Instance.new("TextLabel")
		lbl.Name = `Country_{text}`
		lbl.AnchorPoint = Vector2.new(0.5, 0.5)
		lbl.Size = UDim2.fromOffset(0, 28)
		lbl.AutomaticSize = Enum.AutomaticSize.X
		lbl.BackgroundTransparency = 1
		lbl.Font = Enum.Font.Antique
		lbl.Text = text
		lbl.TextColor3 = Color3.fromRGB(28, 22, 18)
		lbl.TextStrokeColor3 = Color3.fromRGB(224, 214, 194)
		lbl.TextStrokeTransparency = 0.55
		lbl.ZIndex = 1
		lbl.Visible = false
		lbl.Parent = gui
		return lbl
	end

	local function makeCityLabel(name: string, isCapital: boolean): TextLabel
		local lbl = Instance.new("TextLabel")
		lbl.Name = `City_{name}`
		lbl.AnchorPoint = Vector2.new(0.5, 0)
		lbl.Size = UDim2.fromOffset(0, if isCapital then 20 else 16)
		lbl.AutomaticSize = Enum.AutomaticSize.X
		lbl.BackgroundTransparency = 1
		lbl.Font = if isCapital then Enum.Font.GothamBold else Enum.Font.GothamMedium
		lbl.Text = if isCapital then `★ {name}` else `• {name}`
		lbl.TextSize = if isCapital then 14 else 11
		lbl.TextColor3 = if isCapital then Color3.fromRGB(255, 240, 185) else Color3.fromRGB(232, 226, 212)
		lbl.TextStrokeColor3 = Color3.fromRGB(22, 18, 16)
		lbl.TextStrokeTransparency = 0.25
		lbl.ZIndex = if isCapital then 3 else 2
		lbl.Visible = false
		lbl.Parent = gui
		return lbl
	end

	-- Static city labels: every nation capital (★) and VP >= 5 cities (•).
	local capitalProvs: { [number]: boolean } = {}
	for _, n in nations do
		if n.capital and provinces[n.capital] then
			capitalProvs[n.capital] = true
		end
	end
	for id, p in provinces do
		if p.kind == "land" and (capitalProvs[id] or p.victoryPoints >= 5) then
			local wx = p.center[1] * spp
			local wz = p.center[2] * spp
			local wy = ctx:groundY(wx, wz)
			table.insert(cityEntries, {
				id = id,
				isCapital = capitalProvs[id] == true,
				worldPos = Vector3.new(wx, wy, wz),
				label = makeCityLabel(p.name, capitalProvs[id] == true),
			})
		end
	end

	-- Compute largest contiguous landmass per nation, centroid, and principal axis via 2x2 covariance.
	local function recomputeCountries()
		for _, e in countryEntries do
			e.label:Destroy()
		end
		table.clear(countryEntries)

		local owners = ctx.state.owners
		local controllers = ctx.state.controllers
		local provCount = #provinces
		local eff = table.create(provCount, 0)
		local byNation: { [number]: { number } } = {}

		for id = 1, provCount do
			if provinces[id].kind == "land" then
				local c = controllers[id]
				local g = if c and c ~= 0 then c else owners[id]
				eff[id] = g
				if g > 0 then
					local list = byNation[g]
					if not list then
						list = {}
						byNation[g] = list
					end
					table.insert(list, id)
				end
			end
		end

		local visited = table.create(provCount, false)
		for nationId, provList in byNation do
			local nation = nations[nationId]
			if not nation then
				continue
			end
			-- Find largest contiguous component by total pixel area.
			local bestComp: { number }? = nil
			local bestArea = 0
			for _, startId in provList do
				if not visited[startId] then
					local comp = { startId }
					visited[startId] = true
					local areaSum = provinces[startId].area
					local head = 1
					while head <= #comp do
						local cur = comp[head]
						head += 1
						local adj = neighbors[cur]
						if adj then
							for _, nb in adj do
								if not visited[nb] and eff[nb] == nationId then
									visited[nb] = true
									table.insert(comp, nb)
									areaSum += provinces[nb].area
								end
							end
						end
					end
					if areaSum > bestArea then
						bestArea = areaSum
						bestComp = comp
					end
				end
			end

			if not bestComp or bestArea < 40 then
				continue
			end

			-- Area-weighted centroid.
			local sumX, sumY = 0, 0
			for _, pid in bestComp do
				local p = provinces[pid]
				sumX += p.center[1] * p.area
				sumY += p.center[2] * p.area
			end
			local cx = sumX / bestArea
			local cy = sumY / bestArea

			-- 2x2 area-weighted covariance matrix -> principal axis angle & span.
			local cxx, cyy, cxy = 0, 0, 0
			for _, pid in bestComp do
				local p = provinces[pid]
				local dx = p.center[1] - cx
				local dy = p.center[2] - cy
				cxx += dx * dx * p.area
				cyy += dy * dy * p.area
				cxy += dx * dy * p.area
			end
			cxx /= bestArea
			cyy /= bestArea
			cxy /= bestArea

			local trace = cxx + cyy
			local diff = cxx - cyy
			local disc = math.sqrt(diff * diff + 4 * cxy * cxy)
			local lambda1 = (trace + disc) * 0.5
			local angleRad = 0.5 * math.atan2(2 * cxy, diff)
			local angleDeg = math.clamp(math.deg(angleRad), -MAX_ANGLE_DEG, MAX_ANGLE_DEG)
			local spanMap = math.max(math.sqrt(math.max(lambda1, 1)) * 3.2, math.sqrt(bestArea) * 1.1)

			local text = spacedUpper(nation.name)
			local wx, wz = cx * spp, cy * spp
			table.insert(countryEntries, {
				nation = nationId,
				text = text,
				worldPos = Vector3.new(wx, 0, wz),
				angleDeg = angleDeg,
				spanStuds = spanMap * spp,
				label = makeCountryLabel(text),
			})
		end
	end

	recomputeCountries()

	-- Debounced recompute (0.5 s) whenever borders shift.
	local dirty = false
	local dirtyAt = 0
	local stateConn = ctx.state.changed:connect(function()
		dirty = true
		dirtyAt = os.clock()
	end)

	local function place()
		if dirty and os.clock() - dirtyAt >= RECOMPUTE_DEBOUNCE then
			dirty = false
			recomputeCountries()
		end

		local camera = workspace.CurrentCamera
		if not camera then
			return
		end
		local camY = camera.CFrame.Position.Y
		local view = camera.ViewportSize

		-- Country typography: visible above COUNTRY_FADE_MIN, smoothly fading in up to COUNTRY_FADE_MAX.
		local countryAlpha =
			math.clamp((camY - COUNTRY_FADE_MIN) / (COUNTRY_FADE_MAX - COUNTRY_FADE_MIN), 0, 1)
		local showCountries = countryAlpha > 0.02
		for _, e in countryEntries do
			if not showCountries then
				e.label.Visible = false
				continue
			end
			local pt, onScreen = camera:WorldToViewportPoint(e.worldPos)
			if
				not onScreen
				or pt.Z <= 0
				or pt.X < -200
				or pt.X > view.X + 200
				or pt.Y < -100
				or pt.Y > view.Y + 100
			then
				e.label.Visible = false
				continue
			end
			-- Project span to approximate screen width so text scales with zoom.
			local pt2 = camera:WorldToViewportPoint(e.worldPos + Vector3.new(e.spanStuds * 0.5, 0, 0))
			local screenSpan = math.abs(pt2.X - pt.X) * 2
			if screenSpan < 48 then
				e.label.Visible = false
				continue
			end
			local textSize = math.clamp(math.floor(screenSpan / math.max(#e.text * 0.58, 6)), 11, 34)
			e.label.TextSize = textSize
			e.label.Rotation = e.angleDeg
			e.label.Position = UDim2.fromOffset(pt.X, pt.Y)
			local trans = 1 - countryAlpha * 0.88
			e.label.TextTransparency = trans
			e.label.TextStrokeTransparency = math.clamp(trans + 0.35, 0, 1)
			e.label.Visible = true
		end

		-- City dots & names: visible below CITY_SHOW_BELOW, offset below city center.
		local cityAlpha = math.clamp((CITY_SHOW_BELOW - camY) / CITY_FADE_BAND, 0, 1)
		local showCities = cityAlpha > 0.02
		for _, c in cityEntries do
			if not showCities then
				c.label.Visible = false
				continue
			end
			local pt, onScreen = camera:WorldToViewportPoint(c.worldPos)
			if
				not onScreen
				or pt.Z <= 0
				or pt.X < -80
				or pt.X > view.X + 80
				or pt.Y < -40
				or pt.Y > view.Y + 40
			then
				c.label.Visible = false
				continue
			end
			-- Offset cleanly below city center so unit counters above never overlap text.
			c.label.Position = UDim2.fromOffset(pt.X, pt.Y + (if c.isCapital then 26 else 22))
			local trans = 1 - cityAlpha
			c.label.TextTransparency = trans
			c.label.TextStrokeTransparency = math.clamp(trans + 0.25, 0, 1)
			c.label.Visible = true
		end
	end

	RunService:BindToRenderStep(STEP_NAME, Enum.RenderPriority.Camera.Value + 3, place)
	place()

	local self = {}
	function self.destroy(_: MapLabels)
		RunService:UnbindFromRenderStep(STEP_NAME)
		stateConn:disconnect()
		gui:Destroy()
	end
	return self :: MapLabels
end

return MapLabels
