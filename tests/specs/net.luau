--!nocheck
-- Province state replication: server state, deltas and buffer packing (#16).
return function(t, loader)
	local ProvinceCodec = loader.get("ReplicatedStorage.Shared.Net.ProvinceCodec")
	local ProvinceState = loader.get("ServerScriptService.Server.ProvinceState")

	t.test("snapshot round trip", function()
		local b = ProvinceCodec.encodeSnapshot(42, { 1, 2, 0, 3 }, { 1, 3, 0, 3 })
		t.eq(buffer.len(b), 6 + 4 * 2)
		local tick, owners, controllers = ProvinceCodec.decodeSnapshot(b)
		t.eq(tick, 42)
		t.eq(owners, { 1, 2, 0, 3 })
		t.eq(controllers, { 1, 3, 0, 3 })
	end)

	t.test("delta round trip", function()
		local changes = { { id = 7, owner = 2, controller = 2 }, { id = 300, owner = 1, controller = 4 } }
		local tick, decoded = ProvinceCodec.decodeDeltas(ProvinceCodec.encodeDeltas(9, changes))
		t.eq(tick, 9)
		t.eq(decoded, changes)
	end)

	t.test("setOwner records one change per province per tick", function()
		local state = ProvinceState.new({ 1, 1, 2, 0 }, 2)
		t.ok(state:setOwner(3, 1))
		t.ok(state:setOwner(2, 2))
		t.ok(state:setOwner(2, 1)) -- back to the original owner, still reported
		t.eq(state:takeChanges(), {
			{ id = 2, owner = 1, controller = 1 },
			{ id = 3, owner = 1, controller = 1 },
		})
		t.eq(#state:takeChanges(), 0, "changes are cleared after taking")
	end)

	t.test("unchanged owner is not a change", function()
		local state = ProvinceState.new({ 1, 2 }, 2)
		t.ok(state:setOwner(1, 1))
		t.eq(#state:takeChanges(), 0)
	end)

	t.test("occupation changes the controller only", function()
		local state = ProvinceState.new({ 1, 2 }, 2)
		t.ok(state:setController(1, 2))
		t.eq(state.owners[1], 1)
		t.eq(state:takeChanges(), { { id = 1, owner = 1, controller = 2 } })
	end)

	t.test("invalid input is rejected", function()
		local state = ProvinceState.new({ 1, 2 }, 2)
		t.ok(not state:setOwner(0, 1), "id 0")
		t.ok(not state:setOwner(3, 1), "id past the end")
		t.ok(not state:setOwner(1, 3), "unknown nation")
		t.ok(not state:setOwner(1.5, 1), "fractional id")
		t.ok(not state:setOwner(1, 0 / 0), "NaN nation")
		t.eq(#state:takeChanges(), 0)
	end)
end
