--!nocheck
-- HOI4 inner-border glow distance field, occupation hatching, themes, and world basemap/elevation.
return function(t, loader)
	local BorderField = loader.get("ReplicatedStorage.Shared.Map.BorderField")
	local MapStyle = loader.get("ReplicatedStorage.Shared.Map.MapStyle")
	local MapRelief = loader.get("ReplicatedStorage.Shared.Map.MapRelief")
	local ww2 = loader.get("ReplicatedStorage.Data.ww2")

	local function makeGrid(w, h, fn)
		local ids = buffer.create(w * h * 2)
		for y = 0, h - 1 do
			for x = 0, w - 1 do
				buffer.writeu16(ids, (y * w + x) * 2, fn(x, y))
			end
		end
		return ids
	end

	t.test("BorderField.build computes Chamfer (3,4) distance to borders and coast", function()
		-- 40x40 grid: prov 1 (sea, x < 5), prov 2 (nation 1, 5 <= x < 22), prov 3 (nation 2, x >= 22)
		local w, h = 40, 40
		local ids = makeGrid(w, h, function(x)
			if x < 5 then
				return 1
			elseif x < 22 then
				return 2
			end
			return 3
		end)
		local isSea = { true, false, false }
		local owners = { 0, 1, 2 }
		local field = BorderField.build(ids, w, h, isSea, owners, nil)

		-- Coast pixels (x=4 sea, x=5 land) and national border pixels (x=21, x=22) have dist 0.
		t.eq(BorderField.distPxAt(field, 4, 20), 0, "sea touching coast")
		t.eq(BorderField.distPxAt(field, 5, 20), 0, "land touching coast")
		t.eq(BorderField.distPxAt(field, 21, 20), 0, "nation 1 border")
		t.eq(BorderField.distPxAt(field, 22, 20), 0, "nation 2 border")

		-- 1 pixel inward = 1.0 px, 4 pixels inward = 4.0 px.
		t.eq(BorderField.distPxAt(field, 6, 20), 1, "1 px from coast")
		t.eq(BorderField.distPxAt(field, 9, 20), 4, "4 px from coast")
		-- Deep interior (x=35, 13 px from x=22) clamps to MAX_PX = 10.
		t.eq(BorderField.distPxAt(field, 35, 20), BorderField.MAX_PX, "clamped at 10 px")
	end)

	t.test("BorderField.update dirty box matches full rebuild exactly", function()
		-- 48x48 grid with 4 land provinces arranged in quadrants (prov 1..4).
		local w, h = 48, 48
		local ids = makeGrid(w, h, function(x, y)
			if x < 24 and y < 24 then
				return 1
			elseif x >= 24 and y < 24 then
				return 2
			elseif x < 24 and y >= 24 then
				return 3
			end
			return 4
		end)
		local isSea = { false, false, false, false }
		local owners = { 1, 1, 2, 2 }
		local controllers = { 0, 0, 0, 0 }
		local field = BorderField.build(ids, w, h, isSea, owners, controllers)

		-- Nation 2 occupies province 2 (bounds [24..47, 0..23]).
		controllers[2] = 2
		BorderField.update(field, ids, isSea, owners, controllers, 24, 0, 47, 23)
		local expected = BorderField.build(ids, w, h, isSea, owners, controllers)

		local mismatches = 0
		for i = 0, w * h - 1 do
			if buffer.readu8(field.dist, i) ~= buffer.readu8(expected.dist, i) then
				mismatches += 1
			end
		end
		t.eq(mismatches, 0, "dirty-box update must match full build pixel-for-pixel")
		local softMismatches = 0
		for i = 0, w * h - 1 do
			if buffer.readu8(field.soft, i) ~= buffer.readu8(expected.soft, i) then
				softMismatches += 1
			end
		end
		t.eq(softMismatches, 0, "smoothed field after a dirty-box update matches a full build")
	end)

	t.test("HOI4 border glow: strong lip at the border easing smoothly to a see-through interior", function()
		local th = MapStyle.getTheme("default")
		local lipW, lipDark = MapStyle.borderGlowWash(0, false)
		t.ok(math.abs(lipW - th.lipWash) < 1e-6, `border lip wash {lipW}`)
		t.ok(math.abs(lipDark - (1 - th.lipDarken)) < 1e-6, "border lip darken")
		local farW, farDark = MapStyle.borderGlowWash(10.0, false)
		t.eq(farDark, 1, "no darkening inland")
		t.ok(math.abs(farW - th.washInterior) < 1e-6, "interior wash")
		-- Monotonic and without jumps: no step bigger than 0.08 per tenth of a pixel.
		local prev = MapStyle.borderGlowWash(0, false)
		for i = 1, 100 do
			local w = MapStyle.borderGlowWash(i / 10, false)
			t.ok(w <= prev + 1e-9 and prev - w < 0.08, `wash at {i / 10} px: {w} after {prev}`)
			prev = w
		end
		-- Close up the colour is mostly a band at the border: same lip strength or stronger, a much
		-- lighter interior, and still monotonic.
		t.ok(MapStyle.borderGlowWash(0, true) >= MapStyle.borderGlowWash(0, false), "close-up lip")
		t.ok(
			MapStyle.borderGlowWash(10, true) < 0.5 * MapStyle.borderGlowWash(10, false),
			"close-up interior"
		)
		local prevClose = MapStyle.borderGlowWash(0, true)
		for i = 1, 100 do
			local w = MapStyle.borderGlowWash(i / 10, true)
			t.ok(w <= prevClose + 1e-9 and prevClose - w < 0.08, `close-up wash at {i / 10} px: {w}`)
			prevClose = w
		end
	end)

	t.test("country tint keeps the terrain's light and shade", function()
		-- The same country over a lit and a shadowed slope stays lighter on the lit one.
		local r1, g1, b1 = MapStyle.applyBorderGlow(150, 150, 140, 60, 90, 200, 10)
		local r2, g2, b2 = MapStyle.applyBorderGlow(50, 50, 46, 60, 90, 200, 10)
		t.ok(r1 + g1 + b1 > 2 * (r2 + g2 + b2), `lit {r1},{g1},{b1} vs shade {r2},{g2},{b2}`)
		t.ok(b1 > r1, "still tinted toward the country colour")
	end)

	t.test("smoothed border field is smooth across a stair-step border", function()
		-- Diagonal staircase border between two nations: x + y < 40.
		local w, h = 48, 48
		local ids = makeGrid(w, h, function(x, y)
			return if x + y < 40 then 1 else 2
		end)
		local field = BorderField.build(ids, w, h, { false, false }, { 1, 2 }, nil)
		-- Along the stair the raw distance flips between 0 and 1 px; the soft field varies little.
		local lo, hi = math.huge, -math.huge
		for step = 0, 40 do
			local u = 4 + step * 0.5
			local v = 40 - u -- exactly on the diagonal border
			local d = BorderField.softPxAt(field, u, v)
			lo, hi = math.min(lo, d), math.max(hi, d)
		end
		t.ok(hi - lo < 0.35, `soft distance along the border varies {lo}..{hi}`)
		t.ok(BorderField.softPxAt(field, 10, 10) > 5, "far from the border")
	end)

	t.test("occupation diagonal stripes repeat every 8 px with 45% peak alpha", function()
		t.eq(MapStyle.occupationStripeAlpha(0, 0), 0.45, "on stripe center")
		t.eq(MapStyle.occupationStripeAlpha(4, 4), 0.45, "diagonal 45 deg (4+4)%8 == 0")
		t.eq(MapStyle.occupationStripeAlpha(4, 0), 0, "between stripes")
		local r, g, b = MapStyle.applyOccupation(180, 180, 180, 220, 40, 40, 40, 60, 200, 8, 0, 0, false)
		local r2, g2, b2 = MapStyle.applyOccupation(180, 180, 180, 220, 40, 40, 40, 60, 200, 8, 4, 0, false)
		t.ok(r > r2 and b < b2, `stripe should tint toward red owner ({r},{g},{b}) vs ({r2},{g2},{b2})`)
	end)

	t.test("monetizable map themes exist and default gracefully", function()
		t.eq(MapStyle.getTheme("default").id, "default")
		t.eq(MapStyle.getTheme("parchment_brass").id, "parchment_brass")
		t.eq(MapStyle.getTheme("night_ops").id, "night_ops")
		t.eq(MapStyle.getTheme("nonexistent").id, "default")
		t.eq(MapStyle.getTheme(nil).id, "default")
	end)

	t.test("world relief exposes basemap, 3D elevation, and 2-tier rivers", function()
		local scenario = ww2.scenarios.world
		local map = scenario.map
		local relief = MapRelief.decode(scenario.relief(), map.width, map.height)

		t.ok(relief.palette ~= nil and relief.basemap ~= nil, "paletted basemap present")
		t.ok(relief.elevation ~= nil, "elevation heightmap present")
		t.eq(relief.riverBits, 2, "2-bit tiered rivers")

		-- Nil relief returns 0 height safely.
		t.eq(MapRelief.heightAt(nil, 100, 100), 0, "nil relief height is 0")

		-- Mid-Atlantic sea is below 0 (-0.35 studs).
		local atlY = MapRelief.heightAt(relief, 1524, 680)
		t.ok(atlY < 0 and math.abs(atlY - MapRelief.SHORE_DROP) < 0.05, `Atlantic height {atlY}`)

		-- Alps peak rises significantly above plains.
		local maxAlp = 0
		for x = 2000, 2080, 2 do
			for y = 510, 545, 2 do
				local h = MapRelief.heightAt(relief, x, y)
				if h > maxAlp then
					maxAlp = h
				end
			end
		end
		t.ok(maxAlp > 4.0, `Alps peak height {maxAlp} studs`)

		-- Basemap RGB returns valid bytes.
		local br, bg, bb = MapRelief.basemapRgbAt(relief, 1524, 680)
		t.ok(br and bg and bb and bb > br, `Atlantic basemap is blueish ({br},{bg},{bb})`)

		-- Both tier 1 (tributary) and tier 2 (major) rivers exist.
		local t1, t2 = 0, 0
		for y = 0, map.height - 1, 4 do
			for x = 0, map.width - 1, 4 do
				local tier = MapRelief.riverTierAt(relief, x, y)
				if tier == 1 then
					t1 += 1
				elseif tier == 2 then
					t2 += 1
				end
			end
		end
		t.ok(t1 > 100 and t2 > 100, `river tiers sampled: trib={t1}, major={t2}`)
	end)
end
