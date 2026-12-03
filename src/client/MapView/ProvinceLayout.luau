--!strict
--!native
-- Shared deterministic spatial authority for every province (docs/design/20-hoi4-map-and-models.md#21).
-- Computes pole-of-inaccessibility anchor, separated town center & radius, coastal port spot,
-- border-facing fort spots, and 1..3 land-verified garrison unit slots.
-- Pure math with Vector3/CFrame fallback so headless Lune tests can validate every world province.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared.Config)
local MapRaster = require(Shared.Map.MapRaster)
local Scenario = require(Shared.Map.Scenario)
local Schema = require(Shared.Schema)

export type Layout = {
	anchor: Vector3, -- pole of inaccessibility (deepest land point inside province, world studs)
	anchorMapX: number, -- anchor X in map pixels
	anchorMapY: number, -- anchor Y in map pixels
	maxClearance: number, -- studs from anchor to nearest foreign/sea pixel
	townCenter: Vector3?, -- nil if province has no town (VP == 0 and terrain ~= "urban")
	townRadius: number, -- studs, capped to <= 0.42 * maxClearance and <= 14 studs
	portSpot: Vector3?, -- coastal land pixel if slots.port > 0
	portYaw: number, -- water-facing angle in radians
	fortSpots: { CFrame }, -- 1..2 border-facing bunker CFrames if slots.fort > 0
	unitSlots: { Vector3 }, -- 1..3 land-verified garrison positions outside townRadius + 6.5 studs
}

export type Source = {
	map: Schema.MapDef,
	index: Scenario.Index,
	raster: MapRaster.DecodedRaster,
	studsPerPixel: number,
	groundY: ((self: any, worldX: number, worldZ: number) -> number)?,
}

local ProvinceLayout = {}

local UNIT_TOWN_GAP = 6.5 -- studs outside townRadius before unit slots may be placed
local UNIT_SLOT_GAP = 8.5 -- minimum studs between two unit slots in the same province
local UNIT_HALF_FOOTPRINT = 3.0 -- half of 6x6 stud unit mini-diorama footprint
local MAX_TOWN_RADIUS = 14.0
local TOWN_CLEARANCE_RATIO = 0.42

-- Roblox Vector3 / CFrame constructors with pure-table fallback for headless Lune tests.
local hasVector3 = (Vector3 :: any) ~= nil
local hasCFrame = (CFrame :: any) ~= nil

local function makeVec3(x: number, y: number, z: number): Vector3
	if hasVector3 then
		return Vector3.new(x, y, z)
	end
	return ({ X = x, Y = y, Z = z } :: any) :: Vector3
end

local function makeCFrame(x: number, y: number, z: number, yaw: number): CFrame
	if hasCFrame then
		return CFrame.new(x, y, z) * CFrame.Angles(0, yaw, 0)
	end
	return ({ Position = { X = x, Y = y, Z = z }, Yaw = yaw } :: any) :: CFrame
end

local cache: { [any]: { [number]: Layout } } = setmetatable({}, { __mode = "k" }) :: any

local function groundAt(ctx: Source, wx: number, wz: number): number
	local fn = ctx.groundY
	if fn then
		return fn(ctx, wx, wz)
	end
	return 0
end

local function computeLayout(ctx: Source, pid: number): Layout
	local provinces = ctx.map.provinces
	local p = provinces[pid]
	local raster = ctx.raster
	local ids = raster.ids
	local rw, rh = raster.width, raster.height
	local spp = ctx.studsPerPixel

	local b = p.bounds
	local x0, y0, x1, y1 = b[1], b[2], b[3], b[4]
	local bw = math.max(1, x1 - x0)
	local bh = math.max(1, y1 - y0)

	-- 2-pass Manhattan distance transform inside the province's tight bounding box to find the
	-- exact Pole of Inaccessibility (deepest interior pixel from any foreign/sea pixel).
	local stride = bw + 2
	local dist = table.create((bh + 2) * stride, 0)
	for ly = 1, bh do
		local gy = y0 + ly - 1
		local rowOff = gy * rw
		local dRow = ly * stride
		local prevRow = dRow - stride
		for lx = 1, bw do
			local gx = x0 + lx - 1
			if buffer.readu16(ids, (rowOff + gx) * 2) == pid then
				local dLeft = dist[dRow + lx - 1]
				local dUp = dist[prevRow + lx]
				dist[dRow + lx] = (if dLeft < dUp then dLeft else dUp) + 1
			end
		end
	end

	local cxHint, cyHint = p.center[1], p.center[2]
	local bestD = 0
	local bestX, bestY =
		math.clamp(math.floor(cxHint), x0, x1 - 1), math.clamp(math.floor(cyHint), y0, y1 - 1)
	local bestTie = math.huge

	for ly = bh, 1, -1 do
		local dRow = ly * stride
		local nextRow = dRow + stride
		local gy = y0 + ly - 1
		for lx = bw, 1, -1 do
			local d = dist[dRow + lx]
			if d > 0 then
				local dRight = dist[dRow + lx + 1] + 1
				local dDown = dist[nextRow + lx] + 1
				if dRight < d then
					d = dRight
				end
				if dDown < d then
					d = dDown
				end
				dist[dRow + lx] = d
				local gx = x0 + lx - 1
				if d > bestD then
					bestD = d
					bestX, bestY = gx, gy
					local dx, dy = gx + 0.5 - cxHint, gy + 0.5 - cyHint
					bestTie = dx * dx + dy * dy
				elseif d == bestD then
					local dx, dy = gx + 0.5 - cxHint, gy + 0.5 - cyHint
					local tie = dx * dx + dy * dy
					if tie < bestTie then
						bestX, bestY = gx, gy
						bestTie = tie
					end
				end
			end
		end
	end

	local anchorMapX = bestX + 0.5
	local anchorMapY = bestY + 0.5
	local anchorWX = anchorMapX * spp
	local anchorWZ = anchorMapY * spp
	local anchor = makeVec3(anchorWX, groundAt(ctx, anchorWX, anchorWZ), anchorWZ)
	local maxClearance = math.max(bestD, 1) * spp

	-- Town center & radius (nil when province has no town).
	local hasTown = p.kind == "land" and (p.victoryPoints > 0 or p.terrain == "urban")
	local townCenter: Vector3? = nil
	local townRadius = 0
	if hasTown then
		local cfg = Config.Props
		local bld =
			math.clamp(cfg.TownBase + p.victoryPoints * 2 + (if p.terrain == "urban" then 6 else 0), 3, 40)
		townRadius =
			math.min(cfg.TownSpread * math.sqrt(bld), TOWN_CLEARANCE_RATIO * maxClearance, MAX_TOWN_RADIUS)
		townCenter = anchor
	end

	-- Helper: verify all 4 corners of a 6x6 stud footprint lie inside province `pid`.
	local function footprintInside(wx: number, wz: number): boolean
		local h = UNIT_HALF_FOOTPRINT
		return MapRaster.idAt(raster, (wx - h) / spp, (wz - h) / spp) == pid
			and MapRaster.idAt(raster, (wx + h) / spp, (wz - h) / spp) == pid
			and MapRaster.idAt(raster, (wx - h) / spp, (wz + h) / spp) == pid
			and MapRaster.idAt(raster, (wx + h) / spp, (wz + h) / spp) == pid
	end

	-- Garrison unit slots (1..3): separated from townCenter by townRadius + 6.5 studs, >= 8.5 studs apart.
	local unitSlots: { Vector3 } = {}
	if p.kind == "land" then
		local minTownDist = if hasTown then townRadius + UNIT_TOWN_GAP else 0
		local minTownDistSq = minTownDist * minTownDist
		local slotGapSq = UNIT_SLOT_GAP * UNIT_SLOT_GAP
		local minDForFootprint = math.max(1, math.ceil(UNIT_HALF_FOOTPRINT / spp))

		-- Sample candidate interior pixels (stride 2 on very large provinces for speed).
		local step = if bw * bh > 4000 then 2 else 1
		type Cand = { wx: number, wz: number, score: number }
		local strictCands: { Cand } = {}
		local fallbackCands: { Cand } = {}

		for ly = 1, bh, step do
			local dRow = ly * stride
			local gy = y0 + ly - 1
			local wz = (gy + 0.5) * spp
			local dz = wz - anchorWZ
			for lx = 1, bw, step do
				local d = dist[dRow + lx]
				if d > 0 then
					local gx = x0 + lx - 1
					local wx = (gx + 0.5) * spp
					local dx = wx - anchorWX
					local distAnchorSq = dx * dx + dz * dz
					if distAnchorSq >= minTownDistSq then
						-- Prefer deep interior pixels reasonably close to the province heart.
						local score = d * 10 - math.sqrt(distAnchorSq) * 0.25
						if d >= minDForFootprint and footprintInside(wx, wz) then
							table.insert(strictCands, { wx = wx, wz = wz, score = score })
						else
							table.insert(fallbackCands, { wx = wx, wz = wz, score = score })
						end
					end
				end
			end
		end

		local function pickFrom(cands: { Cand })
			table.sort(cands, function(ca: Cand, cb: Cand): boolean
				return ca.score > cb.score
			end)
			for _, c in cands do
				if #unitSlots >= 3 then
					break
				end
				local ok = true
				for _, prev in unitSlots do
					local dx = c.wx - prev.X
					local dz = c.wz - prev.Z
					if dx * dx + dz * dz < slotGapSq then
						ok = false
						break
					end
				end
				if ok then
					table.insert(unitSlots, makeVec3(c.wx, groundAt(ctx, c.wx, c.wz), c.wz))
				end
			end
		end

		pickFrom(strictCands)
		if #unitSlots < 3 then
			pickFrom(fallbackCands)
		end
		-- Ultimate fallback for tiny provinces (smaller than townRadius + 6.5): pick farthest interior
		-- pixel from townCenter (still strictly inside `pid`, never sea).
		if #unitSlots == 0 then
			local farWX, farWZ = anchorWX, anchorWZ
			local farSq = -1
			for ly = 1, bh do
				local dRow = ly * stride
				local gy = y0 + ly - 1
				local wz = (gy + 0.5) * spp
				local dz = wz - anchorWZ
				for lx = 1, bw do
					if dist[dRow + lx] > 0 then
						local gx = x0 + lx - 1
						local wx = (gx + 0.5) * spp
						local dx = wx - anchorWX
						local dSq = dx * dx + dz * dz
						if dSq > farSq then
							farSq = dSq
							farWX, farWZ = wx, wz
						end
					end
				end
			end
			table.insert(unitSlots, makeVec3(farWX, groundAt(ctx, farWX, farWZ), farWZ))
		end
	end

	-- Port spot: coastal land pixel touching sea, closest to anchor, with water-facing yaw.
	local portSpot: Vector3? = nil
	local portYaw = 0
	if p.kind == "land" and (p.slots.port > 0 or p.coastal) then
		local bestPortDist = math.huge
		local bestPX, bestPZ, bestYaw = 0, 0, 0
		local foundPort = false
		local dirs = { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }
		for ly = 1, bh do
			local dRow = ly * stride
			local gy = y0 + ly - 1
			for lx = 1, bw do
				if dist[dRow + lx] == 1 then
					local gx = x0 + lx - 1
					for _, dir in dirs do
						local nx, ny = gx + dir[1], gy + dir[2]
						if nx >= 0 and ny >= 0 and nx < rw and ny < rh then
							local nid = buffer.readu16(ids, (ny * rw + nx) * 2)
							if nid > 0 and provinces[nid].kind == "sea" then
								local wx = (gx + 0.5) * spp
								local wz = (gy + 0.5) * spp
								local dx, dz = wx - anchorWX, wz - anchorWZ
								local dSq = dx * dx + dz * dz
								if dSq < bestPortDist then
									bestPortDist = dSq
									bestPX, bestPZ = wx, wz
									bestYaw = math.atan2(-dir[1], -dir[2])
									foundPort = true
								end
								break
							end
						end
					end
				end
			end
		end
		if foundPort then
			portSpot = makeVec3(bestPX, groundAt(ctx, bestPX, bestPZ), bestPZ)
			portYaw = bestYaw
		end
	end

	-- Fort spots: 1..2 border-facing bunker CFrames when slots.fort > 0.
	local fortSpots: { CFrame } = {}
	if p.kind == "land" and p.slots.fort > 0 then
		local dirs = { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }
		for ly = 1, bh do
			if #fortSpots >= 2 then
				break
			end
			local dRow = ly * stride
			local gy = y0 + ly - 1
			for lx = 1, bw do
				if #fortSpots >= 2 then
					break
				end
				if dist[dRow + lx] == 1 then
					local gx = x0 + lx - 1
					for _, dir in dirs do
						local nx, ny = gx + dir[1], gy + dir[2]
						if nx >= 0 and ny >= 0 and nx < rw and ny < rh then
							local nid = buffer.readu16(ids, (ny * rw + nx) * 2)
							if nid > 0 and nid ~= pid and provinces[nid].kind == "land" then
								local wx = (gx + 0.5) * spp
								local wz = (gy + 0.5) * spp
								local farEnough = true
								for _, f in fortSpots do
									local pos = (f :: any).Position
									local dx, dz = wx - pos.X, wz - pos.Z
									if dx * dx + dz * dz < 144 then -- >= 12 studs apart
										farEnough = false
										break
									end
								end
								if farEnough then
									local yaw = math.atan2(-dir[1], -dir[2])
									table.insert(fortSpots, makeCFrame(wx, groundAt(ctx, wx, wz), wz, yaw))
								end
								break
							end
						end
					end
				end
			end
		end
	end

	return {
		anchor = anchor,
		anchorMapX = anchorMapX,
		anchorMapY = anchorMapY,
		maxClearance = maxClearance,
		townCenter = townCenter,
		townRadius = townRadius,
		portSpot = portSpot,
		portYaw = portYaw,
		fortSpots = fortSpots,
		unitSlots = unitSlots,
	}
end

function ProvinceLayout.get(ctx: Source, provinceId: number): Layout
	local byCtx = cache[ctx]
	if not byCtx then
		byCtx = {}
		cache[ctx] = byCtx
	end
	local layout = byCtx[provinceId]
	if not layout then
		layout = computeLayout(ctx, provinceId)
		byCtx[provinceId] = layout
	end
	return layout
end

return ProvinceLayout
