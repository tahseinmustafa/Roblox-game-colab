--!nocheck
-- Spatial layout invariants across all 1939 world provinces (ProvinceLayout + Bezier MapLinks):
-- 1. Zero sea pixels in any land province anchor, townCenter, portSpot, or unitSlot.
-- 2. Zero town/unit overlaps when province clearance allows both.
-- 3. Zero rail/road Bezier midpoints in water.
return function(t, loader)
	local ProvinceLayout = loader.get("StarterPlayer.StarterPlayerScripts.Client.MapView.ProvinceLayout")
	local MapLinks = loader.get("StarterPlayer.StarterPlayerScripts.Client.MapView.MapLinks")
	local MapRaster = loader.get("ReplicatedStorage.Shared.Map.MapRaster")
	local Scenario = loader.get("ReplicatedStorage.Shared.Map.Scenario")
	local Config = loader.get("ReplicatedStorage.Shared.Config")
	local ww2 = loader.get("ReplicatedStorage.Data.ww2")

	local index = Scenario.index(ww2.scenarios.world)
	local map = index.map
	local raster = MapRaster.decode(map.raster)
	local spp = Config.Map.ScenarioStudsPerPixel.world or 4
	local ctx = {
		map = map,
		index = index,
		raster = raster,
		studsPerPixel = spp,
	}

	t.test(
		"world provinces: zero sea pixels in any anchor, town, or unit slot, and separated town vs units",
		function()
			local provinces = map.provinces
			local landCount = 0
			local townCount = 0
			local seaAnchors = 0
			local seaTowns = 0
			local seaUnits = 0
			local townOverlaps = 0
			local missingSlots = 0

			for id, p in provinces do
				if p.kind == "land" then
					landCount += 1
					local layout = ProvinceLayout.get(ctx, id)

					local aid = MapRaster.idAt(raster, layout.anchor.X / spp, layout.anchor.Z / spp)
					if aid == 0 or provinces[aid].kind == "sea" then
						seaAnchors += 1
					end

					if layout.townCenter then
						townCount += 1
						local tid =
							MapRaster.idAt(raster, layout.townCenter.X / spp, layout.townCenter.Z / spp)
						if tid == 0 or provinces[tid].kind == "sea" then
							seaTowns += 1
						end
					end

					if #layout.unitSlots == 0 then
						missingSlots += 1
					end
					for _, slot in layout.unitSlots do
						local uid = MapRaster.idAt(raster, slot.X / spp, slot.Z / spp)
						if uid == 0 or provinces[uid].kind == "sea" then
							seaUnits += 1
						end
						if layout.townCenter and layout.maxClearance >= layout.townRadius + 10 then
							local dx = slot.X - layout.townCenter.X
							local dz = slot.Z - layout.townCenter.Z
							if math.sqrt(dx * dx + dz * dz) < layout.townRadius + 6.0 then
								townOverlaps += 1
							end
						end
					end
				end
			end

			t.ok(landCount > 3000, `checked {landCount} land provinces`)
			t.ok(townCount > 100, `checked {townCount} towns`)
			t.eq(seaAnchors, 0, "zero anchors on sea pixels")
			t.eq(seaTowns, 0, "zero town centers on sea pixels")
			t.eq(seaUnits, 0, "zero unit slots on sea pixels")
			t.eq(missingSlots, 0, "every land province has >= 1 unit slot")
			t.eq(townOverlaps, 0, "zero town/unit overlaps in provinces with clearance")
		end
	)

	t.test("world Bezier links: zero rail/road midpoints in water", function()
		local provinces = map.provinces
		local links = MapLinks.get(ctx)
		local seaMidpoints = 0
		for _, link in links.links do
			local midId = MapRaster.idAt(raster, link.p1x, link.p1y)
			if midId == 0 or provinces[midId].kind == "sea" then
				seaMidpoints += 1
			end
		end
		t.ok(#links.links > 300, `checked {#links.links} Bezier links`)
		t.eq(seaMidpoints, 0, "zero rail/road Bezier midpoints in water")
	end)
end
