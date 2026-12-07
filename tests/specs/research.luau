--!nocheck
-- WW2 research tree validates and applies year gates (docs/design/17-research-tree.md).
return function(t, loader)
	local ResearchTree = loader.get("ReplicatedStorage.Shared.Content.ResearchTree")
	local vocab = loader.get("ReplicatedStorage.Data.ww2.Vocabulary")
	local tree = loader.get("ReplicatedStorage.Data.ww2.research")

	local function tech(id)
		for _, x in tree.techs do
			if x.id == id then
				return x
			end
		end
		error(`no tech {id}`)
	end

	t.test("the WW2 research tree validates", function()
		local errors = ResearchTree.validate(tree, vocab)
		t.eq(#errors, 0, table.concat(errors, "\n"))
	end)

	t.test("32 techs in 5 branches, 3 to 5 slots", function()
		t.eq(#tree.techs, 32)
		t.eq(#tree.branches, 5)
		t.eq(tree.baseSlots, 3)
		t.eq(tree.maxSlots, 5)
	end)

	t.test("every tech is reachable from what nations know at start", function()
		local known = {}
		for _, x in tree.techs do
			if x.startKnown then
				known[x.id] = true
			end
		end
		local progressed = true
		while progressed do
			progressed = false
			for _, x in tree.techs do
				if ResearchTree.canResearch(x, known) then
					known[x.id] = true
					progressed = true
				end
			end
		end
		for _, x in tree.techs do
			t.ok(known[x.id], `{x.id} is reachable`)
		end
	end)

	t.test("time bands and the early-research penalty", function()
		t.eq(ResearchTree.minutes(tree, tech("support_weapons"), 1938), 3)
		t.eq(ResearchTree.minutes(tree, tech("medium_armor"), 1939), 4)
		t.eq(ResearchTree.minutes(tree, tech("heavy_armor"), 1942), 5)
		t.eq(ResearchTree.minutes(tree, tech("medium_armor"), 1937), 8) -- 2 years early: 4 * (1 + 0.5 * 2)
		t.eq(ResearchTree.minutes(tree, tech("medium_armor"), 1944), 4) -- late is never cheaper
	end)

	t.test("armor works from the first tech", function()
		t.eq(tech("light_armor").requires, nil)
		t.eq(tech("light_armor").year, 1936)
	end)

	t.test("no infantry defense techs", function()
		for _, x in tree.techs do
			for _, e in x.effects do
				t.ok(not (e.kind == "modifier" and e.stat == "defense"), `{x.id} gives defense`)
			end
		end
	end)

	t.test("validator catches a prerequisite from a later year", function()
		local broken = table.clone(tree)
		broken.techs = table.clone(tree.techs)
		for i, x in broken.techs do
			if x.id == "field_maintenance" then
				local c = table.clone(x)
				c.requires = { "heavy_armor" }
				broken.techs[i] = c
			end
		end
		local text = table.concat(ResearchTree.validate(broken, vocab), "\n")
		t.ok(string.find(text, "later year", 1, true), `expected a later-year error:\n{text}`)
	end)
end
