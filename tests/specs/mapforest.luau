--!nocheck
-- Procedural woods (MapForest): green ground gets patchy forest, deserts and the sea none.
return function(t, loader)
	local MapForest = loader.get("ReplicatedStorage.Shared.Map.MapForest")
	local MapRelief = loader.get("ReplicatedStorage.Shared.Map.MapRelief")
	local ww2 = loader.get("ReplicatedStorage.Data.ww2")

	t.test("woods cover part of green Europe, none of the Sahara or the Atlantic", function()
		local scenario = ww2.scenarios.world
		local map = scenario.map
		local relief = MapRelief.decode(scenario.relief(), map.width, map.height)
		local function share(x0, y0, x1, y1, terrain)
			local wooded, n = 0, 0
			for y = y0, y1, 2 do
				for x = x0, x1, 2 do
					local d = MapForest.density(relief, x + 0.5, y + 0.5, terrain)
					t.ok(d >= 0 and d <= 1, `density {d} out of range`)
					if d > 0.3 then
						wooded += 1
					end
					n += 1
				end
			end
			return wooded / n
		end
		-- Germany and France (map pixels).
		local europe = share(1950, 400, 2100, 500, "plains")
		t.ok(europe > 0.08 and europe < 0.7, `wooded share of central Europe {europe}`)
		t.ok(share(1950, 400, 2100, 500, "forest") > europe, "forest provinces are more wooded")
		t.ok(share(1950, 760, 2150, 820, "plains") < 0.01, "Sahara")
		t.eq(share(1500, 500, 1600, 600, "plains"), 0, "Atlantic")
	end)
end
