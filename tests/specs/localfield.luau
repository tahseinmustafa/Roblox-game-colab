--!nocheck
-- LocalField: per-tile smoothed distance to lines (rivers on close-up tiles).
return function(t, loader)
	local LocalField = loader.get("ReplicatedStorage.Shared.Map.LocalField")

	t.test("distance to a straight line, symmetric and capped", function()
		local f = LocalField.build(0, 0, 40, 30, function(x, _y)
			return if x == 20 then 0 else -1
		end)
		local centre = LocalField.sample(f, 20.5, 15.5)
		t.ok(centre < 1, `on the line {centre}`)
		local left = LocalField.sample(f, 17.5, 15.5)
		local right = LocalField.sample(f, 23.5, 15.5)
		t.ok(math.abs(left - right) < 1e-6, `symmetric {left} {right}`)
		t.ok(left > 2.5 and left < 3.5, `3 px away {left}`)
		t.ok(LocalField.sample(f, 2.5, 15.5) == LocalField.MAX_DIST / LocalField.SCALE, "capped far away")
	end)

	t.test("larger seeds make a thinner line", function()
		local thick = LocalField.build(0, 0, 30, 30, function(x)
			return if x == 15 then 0 else -1
		end)
		local thin = LocalField.build(0, 0, 30, 30, function(x)
			return if x == 15 then 2 else -1
		end)
		t.ok(
			LocalField.sample(thin, 16.5, 10.5) > LocalField.sample(thick, 16.5, 10.5),
			"thin line is farther"
		)
	end)

	t.test("diagonal staircase line gives a smooth field along it", function()
		-- Seeds on the staircase y = x (one pixel per row): sampled along the diagonal at a fixed
		-- offset, the distance should barely change between pixel centres and pixel corners.
		local f = LocalField.build(0, 0, 40, 40, function(x, y)
			return if x == y then 0 else -1
		end)
		local lo, hi = math.huge, -math.huge
		for k = 10, 30, 0.25 do
			local d = LocalField.sample(f, k + 2.5, k + 0.5)
			lo = math.min(lo, d)
			hi = math.max(hi, d)
		end
		t.ok(hi - lo < 0.35, `ripple along the diagonal {hi - lo}`)
	end)

	t.test("box offset: sampling uses map coordinates", function()
		local f = LocalField.build(100, 200, 20, 20, function(x, y)
			return if x == 110 and y == 210 then 0 else -1
		end)
		t.ok(LocalField.sample(f, 110.5, 210.5) < 1.5, "seed found at its map position")
		t.ok(LocalField.sample(f, 104.5, 210.5) > 5, "far from the seed")
	end)
end
