--!nocheck
-- Counter styles are cosmetic and complete (unit counters, NATO toggle).
return function(t, loader)
	local CounterStyles = loader.get("StarterPlayer.StarterPlayerScripts.Client.MapView.CounterStyles")
	local ww2 = loader.get("ReplicatedStorage.Data.ww2")
	local Config = loader.get("ReplicatedStorage.Shared.Config")

	local function noPasses()
		return false
	end

	t.test("the default style exists and is free", function()
		local style = CounterStyles.byId[Config.Counters.DefaultStyle]
		t.ok(style, "default style registered")
		t.eq(style.passId, nil, "free")
		t.ok(CounterStyles.byId[CounterStyles.DEFAULT], "module default registered")
	end)

	t.test("NATO symbols are optional: a free non-NATO style exists", function()
		local free = 0
		for _, style in CounterStyles.list do
			if CounterStyles.usable(style, noPasses) then
				free += 1
			end
		end
		t.ok(free >= 2, "at least two free styles")
		t.eq(CounterStyles.nextUsable("nato", noPasses).id, "simple")
		t.eq(CounterStyles.nextUsable("simple", noPasses).id, "nato", "cycles back")
	end)

	t.test("every template symbol is a known symbol with a simple label", function()
		local known = {}
		for _, s in CounterStyles.SYMBOLS do
			known[s] = true
			t.ok(CounterStyles.SIMPLE_LABELS[s], `label for {s}`)
		end
		for id, template in ww2.templates do
			t.ok(known[template.symbol], `{id} symbol {template.symbol}`)
		end
	end)

	t.test("paid styles are locked without the pass", function()
		local paid = { id = "test", name = "Test", passId = 123, paper = {}, ink = {}, draw = function() end }
		t.ok(not CounterStyles.usable(paid, noPasses), "locked")
		t.ok(
			CounterStyles.usable(paid, function(id)
				return id == 123
			end),
			"unlocked by its pass"
		)
	end)
end
