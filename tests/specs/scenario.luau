--!nocheck
-- Era pack data: the WW2 test theater and the 5-province sample load and validate (#6, #10).
return function(t, loader)
	local Scenario = loader.get("ReplicatedStorage.Shared.Map.Scenario")
	local ww2 = loader.get("ReplicatedStorage.Data.ww2")

	t.test("ww2 era pack has the test and sample scenarios", function()
		t.eq(ww2.id, "ww2")
		t.ok(ww2.scenarios.test, "test scenario")
		t.ok(ww2.scenarios.sample, "sample scenario")
	end)

	for _, id in { "sample", "test" } do
		t.test(`{id} scenario validates`, function()
			local errors = Scenario.validate(ww2.scenarios[id])
			t.eq(#errors, 0, table.concat(errors, "\n"))
		end)

		t.test(`{id} scenario triangles cover each province`, function()
			for _, p in ww2.scenarios[id].map.provinces do
				local area = 0
				local tri = p.triangles
				for i = 1, #tri, 6 do
					local ax, ay, bx, by, cx, cy =
						tri[i], tri[i + 1], tri[i + 2], tri[i + 3], tri[i + 4], tri[i + 5]
					area += math.abs((bx - ax) * (cy - ay) - (by - ay) * (cx - ax)) / 2
				end
				t.ok(
					math.abs(area - p.area) <= math.max(0.15 * p.area, 4),
					`province {p.id}: triangles {area} vs {p.area} px`
				)
			end
		end)
	end

	t.test("sample scenario matches its source", function()
		local index = Scenario.index(ww2.scenarios.sample)
		t.eq(#index.map.provinces, 5)
		t.eq(#index.map.adjacencies, 7)
		t.eq(index.nationIndexByTag.AAA, 1)
		t.eq(index.startOwners, { 1, 1, 2, 2, 0 })
		t.eq(index.map.provinces[5].kind, "sea")
		t.ok(index.map.provinces[4].coastal, "Marsh Gate is coastal")
		t.ok(not index.map.provinces[1].coastal, "North Hill is inland")
		local river = false
		for _, a in index.map.adjacencies do
			if a.a == 1 and a.b == 3 then
				river = a.river
			end
		end
		t.ok(river, "1-3 border is a river")
	end)

	t.test("test theater has about 100 land provinces and 4 nations", function()
		local index = Scenario.index(ww2.scenarios.test)
		local land, sea = 0, 0
		for id, p in index.map.provinces do
			if p.kind == "land" then
				land += 1
				t.ok(index.startOwners[id] > 0, `land province {id} has an owner`)
				t.ok(#index.neighbors[id] > 0, `province {id} has neighbors`)
			else
				sea += 1
			end
		end
		t.eq(land, 100)
		t.ok(sea >= 4, "has sea zones")
		t.eq(#index.nations, 4)
	end)

	t.test("validate reports bad data", function()
		local scenario = ww2.scenarios.sample
		local broken = table.clone(scenario)
		broken.map = table.clone(scenario.map)
		broken.map.provinces = table.clone(scenario.map.provinces)
		local p = table.clone(broken.map.provinces[2])
		p.owner = "ZZZ"
		p.infrastructure = 9
		broken.map.provinces[2] = p
		local errors = Scenario.validate(broken)
		t.eq(#errors, 2, table.concat(errors, "\n"))
	end)
end
