--!nocheck
-- Political map colors and borders (#15).
return function(t, loader)
	local MapStyle = loader.get("ReplicatedStorage.Shared.Map.MapStyle")
	local Signal = loader.get("ReplicatedStorage.Shared.Signal")

	local land = { kind = "land", terrain = "plains" }

	t.test("sea zones ignore owners", function()
		t.eq(MapStyle.fill({ kind = "sea", terrain = "plains" }, { 255, 0, 0 }), MapStyle.SEA)
	end)

	t.test("owner color washes over terrain", function()
		local plain = MapStyle.fill(land, nil)
		local red = MapStyle.fill(land, { 255, 0, 0 })
		local blue = MapStyle.fill(land, { 0, 0, 255 })
		t.ok(red[1] > plain[1] and red[3] < plain[3], "red wash")
		t.ok(blue[3] > plain[3] and blue[1] < plain[1], "blue wash")
		for _, c in { plain, red, blue } do
			for i = 1, 3 do
				t.ok(c[i] >= 0 and c[i] <= 255 and c[i] == math.floor(c[i]), "0..255 integers")
			end
		end
	end)

	t.test("border kinds", function()
		t.eq(MapStyle.borderKind("land", "land", 1, 2), "nation")
		t.eq(MapStyle.borderKind("land", "land", 1, 1), "province")
		t.eq(MapStyle.borderKind("land", "sea", 1, 0), "coast")
		t.eq(MapStyle.borderKind("sea", "sea", 0, 0), "sea")
	end)

	t.test("grain stays in range", function()
		for y = 0, 50 do
			for x = 0, 50 do
				local g = MapStyle.grain(x, y)
				t.ok(g >= -1 and g <= 1, `grain {g}`)
			end
		end
	end)

	t.test("occupied land mixes toward the occupier", function()
		local land = { kind = "land", terrain = "plains" }
		local red, blue = { 255, 0, 0 }, { 0, 0, 255 }
		local owned = MapStyle.fill(land, red)
		local occupiedByBlue = MapStyle.occupiedFill(land, red, blue)
		local blueFill = MapStyle.fill(land, blue)
		t.ok(
			occupiedByBlue[3] > owned[3] and occupiedByBlue[3] <= blueFill[3],
			"bluer than owned, not past blue"
		)
		t.ok(occupiedByBlue[1] < owned[1], "less red")
	end)

	t.test("signal connects, fires and disconnects", function()
		local signal = Signal.new()
		local got = {}
		local connection = signal:connect(function(a, b)
			table.insert(got, a + b)
		end)
		signal:fire(1, 2)
		connection:disconnect()
		signal:fire(5, 5)
		t.eq(got, { 3 })
	end)
end
