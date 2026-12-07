--!nocheck
-- Province-ID raster decoding and picking (#14).
return function(t, loader)
	local MapRaster = loader.get("ReplicatedStorage.Shared.Map.MapRaster")
	local ww2 = loader.get("ReplicatedStorage.Data.ww2")

	t.test("decoded pixel counts match province areas", function()
		local map = ww2.scenarios.test.map
		local decoded = MapRaster.decode(map.raster)
		local counts = {}
		for y = 0, map.height - 1 do
			for x = 0, map.width - 1 do
				local id = MapRaster.idAt(decoded, x, y)
				counts[id] = (counts[id] or 0) + 1
			end
		end
		for _, p in map.provinces do
			t.eq(counts[p.id], p.area, `province {p.id} area`)
		end
	end)

	t.test("sample raster lookups", function()
		local decoded = MapRaster.decode(ww2.scenarios.sample.map.raster)
		t.eq(MapRaster.idAt(decoded, 0, 0), 1)
		t.eq(MapRaster.idAt(decoded, 20.7, 3.2), 2)
		t.eq(MapRaster.idAt(decoded, 1, 20), 3)
		t.eq(MapRaster.idAt(decoded, 47, 31), 5)
		t.eq(MapRaster.idAt(decoded, -1, 0), 0)
		t.eq(MapRaster.idAt(decoded, 48, 0), 0)
	end)
end
