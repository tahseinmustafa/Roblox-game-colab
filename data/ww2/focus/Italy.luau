--!strict
-- Italy flavor focus tree.
-- Design: docs/design/16-focus-trees-majors.md. Numbers are starting guesses for playtesting.

local FocusTree = require(script.Parent.Parent.Parent.Parent.Shared.Content.FocusTree)

local data: FocusTree.Tree = {
	id = "ita",
	name = "Italy",
	kind = "flavor",
	nation = "ITA",
	historicalParty = "fascist",
	focuses = {
		{
			id = "ita_med_ambitions",
			name = "Mediterranean Ambitions",
			desc = "Your ships count 15% more toward supremacy in central Mediterranean sea zones.",
			column = "root",
			minutes = 1,
			effects = {
				{
					kind = "modifier",
					stat = "naval_supremacy",
					amount = 15,
					scope = "region:central_mediterranean",
				},
			},
		},
		{
			id = "ita_alpine_hydro",
			name = "Alpine Hydro Power",
			desc = "+2 civilian factories.",
			column = "industry",
			minutes = 3,
			requires = {
				{ "ita_med_ambitions" },
			},
			effects = {
				{
					kind = "build",
					building = "civilian_factory",
					amount = 2,
					at = "home",
				},
			},
		},
		{
			id = "ita_libyan_oil_survey",
			name = "Libyan Oil Survey",
			desc = "After 10 minutes, Libya counts as one oil province (alternate history).",
			column = "industry",
			minutes = 3,
			requires = {
				{ "ita_alpine_hydro" },
			},
			effects = {
				{
					kind = "special",
					special = "oil_survey",
					scope = "region:libya",
					minutes = 10,
				},
			},
		},
		{
			id = "ita_industrial_consortium",
			name = "Industrial Consortium",
			desc = "New production lines start at 50% efficiency.",
			column = "industry",
			minutes = 3,
			requires = {
				{ "ita_libyan_oil_survey" },
			},
			effects = {
				{
					kind = "modifier",
					stat = "production_efficiency_start",
					amount = 50,
				},
			},
		},
		{
			id = "ita_polytechnics",
			name = "Polytechnic Institutes",
			desc = "+1 research slot.",
			column = "industry",
			minutes = 3,
			requires = {
				{ "ita_industrial_consortium" },
			},
			effects = {
				{
					kind = "researchSlot",
					amount = 1,
				},
			},
		},
		{
			id = "ita_northern_arms",
			name = "Northern Arms Works",
			desc = "+3 military factories.",
			column = "industry",
			minutes = 3,
			requires = {
				{ "ita_polytechnics" },
			},
			effects = {
				{
					kind = "build",
					building = "military_factory",
					amount = 3,
					at = "region:northern_italy",
				},
			},
		},
		{
			id = "ita_fast_fleet",
			name = "Fast Fleet Program",
			desc = "Italian ships +10% speed.",
			column = "military",
			minutes = 3,
			requires = {
				{ "ita_med_ambitions" },
			},
			effects = {
				{
					kind = "modifier",
					stat = "ship_speed",
					amount = 10,
				},
			},
		},
		{
			id = "ita_carrier_conversion",
			name = "Carrier Conversion",
			desc = "1 free light carrier (alternate history). Locks Torpedo Boat Flotillas.",
			column = "military",
			minutes = 3,
			requires = {
				{ "ita_fast_fleet" },
			},
			exclusiveWith = { "ita_torpedo_boats" },
			effects = {
				{
					kind = "units",
					unit = "light_carrier",
					amount = 1,
					size = "ship",
					at = "home",
				},
			},
		},
		{
			id = "ita_torpedo_boats",
			name = "Torpedo Boat Flotillas",
			desc = "+20% supremacy in sea zones next to the Italian coast. Locks Carrier Conversion.",
			column = "military",
			minutes = 3,
			requires = {
				{ "ita_fast_fleet" },
			},
			exclusiveWith = { "ita_carrier_conversion" },
			effects = {
				{
					kind = "modifier",
					stat = "naval_supremacy",
					amount = 20,
					scope = "home_sea",
				},
			},
		},
		{
			id = "ita_alpine_corps",
			name = "Alpine Corps",
			desc = "Mountain brigades unlocked; a free general with a mountain trait.",
			column = "military",
			minutes = 3,
			requires = {
				{ "ita_carrier_conversion", "ita_torpedo_boats" },
			},
			effects = {
				{
					kind = "unlock",
					unlock = "unit:mountain",
				},
				{
					kind = "general",
					trait = "mountaineer",
				},
			},
		},
		{
			id = "ita_frogman_raids",
			name = "Frogman Raids",
			desc = "Once every 10 minutes, damage one enemy fleet docked in a port next to your sea zones.",
			column = "military",
			minutes = 3,
			requires = {
				{ "ita_alpine_corps" },
			},
			effects = {
				{
					kind = "special",
					special = "frogman_raids",
					minutes = 10,
				},
			},
		},
		{
			id = "ita_east_african_army",
			name = "East African Army",
			desc = "3 divisions in Italian East Africa.",
			column = "military",
			minutes = 3,
			requires = {
				{ "ita_med_ambitions" },
			},
			effects = {
				{
					kind = "units",
					unit = "infantry",
					amount = 3,
					size = "division",
					at = "region:east_africa",
				},
			},
		},
		{
			id = "ita_albanian_protectorate",
			name = "Albanian Protectorate",
			desc = "Instant war goal on Albania.",
			column = "political",
			minutes = 3,
			requires = {
				{ "ita_med_ambitions" },
			},
			parties = { "fascist" },
			effects = {
				{
					kind = "warGoal",
					target = "ALB",
					instant = true,
				},
			},
		},
		{
			id = "ita_balkan_pressure",
			name = "Balkan Pressure",
			desc = "War goal justification against Greece and Yugoslavia -50%.",
			column = "political",
			minutes = 3,
			requires = {
				{ "ita_albanian_protectorate" },
			},
			parties = { "fascist" },
			effects = {
				{
					kind = "modifier",
					stat = "war_goal_time",
					amount = -50,
					scope = "targets:GRC,YUG",
				},
			},
		},
		{
			id = "ita_join_axis",
			name = "Join the Axis",
			desc = "Instant Axis membership if the Axis exists; Germany's lend-lease to Italy loses no efficiency. Locks Non-Belligerence.",
			column = "political",
			minutes = 3,
			requires = {
				{ "ita_balkan_pressure" },
			},
			exclusiveWith = { "ita_non_belligerence" },
			parties = { "fascist" },
			effects = {
				{
					kind = "diplomacy",
					action = "join_faction",
					scope = "axis",
				},
				{
					kind = "special",
					special = "free_lend_lease",
					targets = { "DEU" },
				},
			},
		},
		{
			id = "ita_non_belligerence",
			name = "Non-Belligerence",
			desc = "For 15 minutes, democracies need a war goal to declare on Italy; +10% IP while at peace. Locks Join the Axis.",
			column = "political",
			minutes = 3,
			requires = {
				{ "ita_balkan_pressure" },
			},
			exclusiveWith = { "ita_join_axis" },
			parties = { "fascist" },
			effects = {
				{
					kind = "special",
					special = "protected_from_democracies",
					minutes = 15,
				},
				{
					kind = "modifier",
					stat = "ip_at_peace",
					amount = 10,
				},
			},
		},
		{
			id = "ita_central_med_control",
			name = "Central Mediterranean Control",
			desc = "Invasions across the Mediterranean need 50% supremacy instead of 60%.",
			column = "political",
			minutes = 3,
			requires = {
				{ "ita_join_axis", "ita_non_belligerence" },
			},
			parties = { "fascist" },
			effects = {
				{
					kind = "modifier",
					stat = "invasion_supremacy_needed",
					amount = -10,
					scope = "region:mediterranean",
				},
			},
		},
		{
			id = "ita_crown_cabinet",
			name = "Crown Restores the Cabinet",
			desc = "+2 civilian factories; Italy may join the Allies.",
			column = "political",
			minutes = 3,
			requires = {
				{ "ita_med_ambitions" },
			},
			parties = { "democratic", "communist", "non_aligned" },
			effects = {
				{
					kind = "build",
					building = "civilian_factory",
					amount = 2,
					at = "home",
				},
				{
					kind = "diplomacy",
					action = "join_faction",
					scope = "allies",
				},
			},
		},
		{
			id = "ita_adriatic_settlement",
			name = "Adriatic Settlement",
			desc = "Offers a non-aggression pact to Yugoslavia.",
			column = "political",
			minutes = 3,
			requires = {
				{ "ita_crown_cabinet" },
			},
			parties = { "democratic", "communist", "non_aligned" },
			effects = {
				{
					kind = "diplomacy",
					action = "offer_non_aggression",
					targets = { "YUG" },
				},
			},
		},
		{
			id = "ita_med_accord",
			name = "Mediterranean Accord",
			desc = "Creates a custom faction and invites Greece and Yugoslavia.",
			column = "political",
			minutes = 3,
			requires = {
				{ "ita_adriatic_settlement" },
			},
			parties = { "democratic", "communist", "non_aligned" },
			effects = {
				{
					kind = "diplomacy",
					action = "create_faction",
					scope = "custom",
				},
				{
					kind = "diplomacy",
					action = "invite_to_faction",
					targets = { "GRC", "YUG" },
				},
			},
		},
		{
			id = "ita_north_africa_command",
			name = "North Africa Command",
			desc = "A new supply hub at Tobruk; motorized use half the fuel in desert provinces. Needs 2 of the 3 columns.",
			column = "capstone",
			minutes = 5,
			requires = {
				{ "ita_northern_arms" },
				{ "ita_frogman_raids" },
				{ "ita_central_med_control", "ita_med_accord" },
			},
			requiresCount = 2,
			effects = {
				{
					kind = "special",
					special = "supply_hub",
					scope = "region:tobruk",
				},
				{
					kind = "modifier",
					stat = "fuel_use",
					amount = -50,
					scope = "motorized_in_desert",
				},
			},
		},
	},
}

return data
