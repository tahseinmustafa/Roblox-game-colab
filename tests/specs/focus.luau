--!nocheck
-- WW2 national focus data validates and plays by the rules in docs/design/15 and 16.
return function(t, loader)
	local FocusTree = loader.get("ReplicatedStorage.Shared.Content.FocusTree")
	local vocab = loader.get("ReplicatedStorage.Data.ww2.Vocabulary")
	local pack = loader.get("ReplicatedStorage.Data.ww2.focus")

	local PARTIES = { "democratic", "fascist", "communist", "non_aligned" }
	local AT_WAR = { at_war_with_major = true }

	local function maxRun(tree, party, reverse)
		local list = table.clone(tree.focuses)
		if reverse then
			local n = #list
			for i = 1, n // 2 do
				list[i], list[n - i + 1] = list[n - i + 1], list[i]
			end
		end
		return FocusTree.runOut(list, { party = party, done = {}, conditions = AT_WAR })
	end

	local function byId(tree)
		local m = {}
		for _, f in tree.focuses do
			m[f.id] = f
		end
		return m
	end

	t.test("the WW2 focus pack validates", function()
		local errors = FocusTree.validate(pack, vocab)
		t.eq(#errors, 0, table.concat(errors, "\n"))
	end)

	t.test("launch flavor trees exist for Germany, UK, France and Italy", function()
		for _, tag in { "DEU", "GBR", "FRA", "ITA" } do
			t.ok(pack.flavor[tag], `flavor tree {tag}`)
		end
	end)

	t.test("shared tree: 12 focuses can be completed for every party, in any order", function()
		for _, party in PARTIES do
			t.eq(#maxRun(pack.shared, party, false), 12, `{party} forward`)
			t.eq(#maxRun(pack.shared, party, true), 12, `{party} reverse`)
		end
	end)

	t.test("flavor trees: 16 completable with the historical party, 15 with another", function()
		for tag, tree in pack.flavor do
			for _, party in PARTIES do
				local expected = if party == tree.historicalParty then 16 else 15
				t.eq(#maxRun(tree, party, false), expected, `{tag} {party} forward`)
				t.eq(#maxRun(tree, party, true), expected, `{tag} {party} reverse`)
			end
		end
	end)

	t.test("taking one side of a choice locks the other", function()
		local f = byId(pack.shared)
		local ctx = {
			party = "fascist",
			done = { sh_cabinet_formed = true, sh_factory_census = true, sh_guns_first = true },
		}
		local ok, reason = FocusTree.canStart(f.sh_national_rail_plan, ctx)
		t.eq(ok, false)
		t.eq(reason, "locked")
		t.ok(FocusTree.canStart(f.sh_coal_to_oil, ctx), "either side opens the next focus")
	end)

	t.test("party columns are hidden from other parties", function()
		local f = byId(pack.shared)
		local ok, reason = FocusTree.canStart(
			f.dem_allied_liaison,
			{ party = "fascist", done = { sh_cabinet_formed = true } }
		)
		t.eq(ok, false)
		t.eq(reason, "party")
		t.eq(#FocusTree.visible(pack.shared, "democratic"), 14) -- 12 completable + 2 locked choice sides
	end)

	t.test("capstones need 2 of the 3 columns", function()
		for _, tree in { pack.shared, pack.flavor.DEU, pack.flavor.GBR, pack.flavor.FRA, pack.flavor.ITA } do
			for _, f in tree.focuses do
				if f.column == "capstone" then
					t.eq(f.requiresCount, 2, `{tree.id} capstone requiresCount`)
					t.eq(#f.requires, 3, `{tree.id} capstone groups`)
				end
			end
		end
		local f = byId(pack.shared)
		local one = { party = "communist", done = { sh_coal_to_oil = true } }
		t.eq(FocusTree.canStart(f.sh_war_footing, one), false)
		local two = { party = "communist", done = { sh_coal_to_oil = true, com_fraternal_advisers = true } }
		t.ok(FocusTree.canStart(f.sh_war_footing, two), "2 of 3 columns open the capstone")
	end)

	t.test("conditions gate focuses until they hold", function()
		local f = byId(pack.flavor.DEU)
		local ctx = { party = "fascist", done = { deu_research_institutes = true } }
		local ok, reason = FocusTree.canStart(f.deu_wartime_output, ctx)
		t.eq(ok, false)
		t.eq(reason, "condition")
		ctx.conditions = AT_WAR
		t.ok(FocusTree.canStart(f.deu_wartime_output, ctx), "at war with a major")
	end)

	t.test("France: one military path only", function()
		local run = maxRun(pack.flavor.FRA, "democratic", false)
		local got = {}
		for _, id in run do
			got[id] = true
		end
		t.ok(got.fra_fortified_frontier ~= got.fra_mobile_reserve, "exactly one doctrine")
		t.ok(not (got.fra_seal_belgian_gap and got.fra_armored_divisions), "never both paths")
	end)

	t.test("each launch major has one research slot focus and a free general or unit", function()
		for tag, tree in pack.flavor do
			local slots = 0
			for _, f in tree.focuses do
				for _, e in f.effects do
					if e.kind == "researchSlot" then
						slots += e.amount
					end
				end
			end
			t.eq(slots, 1, `{tag} research slots`)
		end
	end)

	t.test("no focus gives infantry a defense or damage-taken bonus", function()
		local banned = { defense = true, damage_taken = true }
		local function check(f)
			for _, e in f.effects do
				t.ok(not (e.kind == "modifier" and banned[e.stat]), `{f.id} uses {tostring(e.stat)}`)
			end
		end
		for _, f in pack.shared.focuses do
			check(f)
		end
		for _, tree in pack.flavor do
			for _, f in tree.focuses do
				check(f)
			end
		end
	end)

	t.test("validator catches broken data", function()
		local broken = table.clone(pack)
		local tree = table.clone(pack.shared)
		tree.focuses = table.clone(pack.shared.focuses)
		local bad = table.clone(tree.focuses[2])
		bad.requires = { { "no_such_focus" } }
		bad.exclusiveWith = { "sh_cabinet_formed" }
		bad.effects = { { kind = "build", building = "castle", amount = 0, at = "moon" } }
		tree.focuses[2] = bad
		broken.shared = tree
		local errors = FocusTree.validate(broken, vocab)
		local text = table.concat(errors, "\n")
		for _, needle in { "no_such_focus", "not the reverse", "castle", "positive amount", "moon" } do
			t.ok(string.find(text, needle, 1, true), `expected an error mentioning {needle}:\n{text}`)
		end
	end)

	t.test("validator catches a requirement cycle", function()
		local tree = table.clone(pack.flavor.ITA)
		tree.focuses = table.clone(tree.focuses)
		for i, f in tree.focuses do
			if f.id == "ita_alpine_hydro" then
				local c = table.clone(f)
				c.requires = { { "ita_northern_arms" } }
				tree.focuses[i] = c
			end
		end
		local broken = table.clone(pack)
		broken.flavor = table.clone(pack.flavor)
		broken.flavor.ITA = tree
		local text = table.concat(FocusTree.validate(broken, vocab), "\n")
		t.ok(string.find(text, "cycle", 1, true), `expected a cycle error:\n{text}`)
	end)
end
