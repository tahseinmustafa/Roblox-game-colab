--!nocheck
-- Relief and river rasters (MapRelief) decoded from the generated world Relief.luau.
return function(t, loader)
	local MapRelief = loader.get("ReplicatedStorage.Shared.Map.MapRelief")
	local ww2 = loader.get("ReplicatedStorage.Data.ww2")

	t.test("base64 decodes with and without padding", function()
		t.eq(buffer.tostring(MapRelief.base64("TWFu")), "Man")
		t.eq(buffer.tostring(MapRelief.base64("TWE=")), "Ma")
		t.eq(buffer.tostring(MapRelief.base64("TQ==")), "M")
	end)

	t.test("world relief: flat sea, shaded Alps, rivers on land", function()
		local scenario = ww2.scenarios.world
		local map = scenario.map
		local relief = MapRelief.decode(scenario.relief(), map.width, map.height)
		t.eq(relief.width * relief.scale, map.width)
		-- Mid-Atlantic is flat.
		t.ok(math.abs(MapRelief.shadeAt(relief, 1524, 680, 1) - 1) < 0.05, "Atlantic flat")
		-- The Alps (around 2037, 525 on this map) vary a lot.
		local lo, hi = 2, 0
		for x = 2000, 2070, 2 do
			local v = MapRelief.shadeAt(relief, x, 525, 1)
			lo, hi = math.min(lo, v), math.max(hi, v)
		end
		t.ok(hi - lo > 0.15, `Alps relief range {hi - lo}`)
		local riverPixels = 0
		for y = 0, map.height - 1, 3 do
			for x = 0, map.width - 1, 3 do
				if MapRelief.riverAt(relief, x, y) then
					riverPixels += 1
				end
			end
		end
		t.ok(riverPixels > 500, `river pixels sampled {riverPixels}`)
	end)
end
