--!nocheck
-- Rail and road network of the living map (client MapLinks): a sparse network, on land.
return function(t, loader)
	local MapLinks = loader.get("StarterPlayer.StarterPlayerScripts.Client.MapView.MapLinks")
	local Scenario = loader.get("ReplicatedStorage.Shared.Map.Scenario")
	local ww2 = loader.get("ReplicatedStorage.Data.ww2")

	t.test("world map: trunk lines, not a link between every pair of neighbours", function()
		local index = Scenario.index(ww2.scenarios.world)
		local start = os.clock()
		local links = MapLinks.get({ map = index.map, index = index })
		local seconds = os.clock() - start
		local rail, road, pairs_ = 0, 0, 0
		for _, link in links.links do
			if link.rail then
				rail += 1
			else
				road += 1
			end
			t.eq(index.map.provinces[link.a].kind, "land")
			t.eq(index.map.provinces[link.b].kind, "land")
		end
		for id, list in index.neighbors do
			if index.map.provinces[id].kind == "land" then
				pairs_ += #list
			end
		end
		t.ok(rail > 200, `rail links {rail}`)
		t.ok(road > 100, `road links {road}`)
		t.ok(rail + road < pairs_ / 6, `{rail + road} links of {pairs_ // 2} neighbour pairs`)
		t.ok(seconds < 2, `built in {seconds} s`)
	end)
end
