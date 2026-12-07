--!strict
-- France flavor focus tree.
-- Design: docs/design/16-focus-trees-majors.md. Numbers are starting guesses for playtesting.

local FocusTree = require(script.Parent.Parent.Parent.Parent.Shared.Content.FocusTree)

local data: FocusTree.Tree = {
	id = "fra",
	name = "France",
	kind = "flavor",
	nation = "FRA",
	historicalParty = "democratic",
	focuses = {
		{
			id = "fra_defense_budget",
			name = "National Defense Budget",
			desc = "+2 military factories.",
			column = "root",
			minutes = 1,
			effects = {
				{
					kind = "build",
					building = "military_factory",
					amount = 2,
					at = "home",
				},
			},
		},
		{
			id = "fra_nationalized_arms",
			name = "Nationalized Arms Plants",
			desc = "Production line efficiency grows 50% faster.",
			column = "industry",
			minutes = 3,
			requires = {
				{ "fra_defense_budget" },
			},
			effects = {
				{
					kind = "modifier",
					stat = "production_efficiency_growth",
					amount = 50,
				},
			},
		},
		{
			id = "fra_levant_oil",
			name = "Levant Oil Concession",
			desc = "Fuel status +1 step while France holds Syria and Lebanon.",
			column = "industry",
			minutes = 3,
			requires = {
				{ "fra_nationalized_arms" },
			},
			effects = {
				{
					kind = "special",
					special = "fuel_from_oil_deal",
					scope = "region:levant",
					amount = 1,
				},
			},
		},
		{
			id = "fra_southern_industry",
			name = "Southern Industrial Zone",
			desc = "+2 military factories in southern France.",
			column = "industry",
			minutes = 3,
			requires = {
				{ "fra_levant_oil" },
			},
			effects = {
				{
					kind = "build",
					building = "military_factory",
					amount = 2,
					at = "region:southern_france",
				},
			},
		},
		{
			id = "fra_research_center",
			name = "National Research Center",
			desc = "+1 research slot.",
			column = "industry",
			minutes = 3,
			requires = {
				{ "fra_southern_industry" },
			},
			effects = {
				{
					kind = "researchSlot",
					amount = 1,
				},
			},
		},
		{
			id = "fra_rearmament_credits",
			name = "Rearmament Credits",
			desc = "+3 military factories; civilian output -10% for 10 minutes.",
			column = "industry",
			minutes = 3,
			requires = {
				{ "fra_research_center" },
			},
			effects = {
				{
					kind = "build",
					building = "military_factory",
					amount = 3,
					at = "home",
				},
				{
					kind = "modifier",
					stat = "factory_output",
					amount = -10,
					scope = "civilian",
					minutes = 10,
				},
			},
		},
		{
			id = "fra_fortified_frontier",
			name = "Fortified Frontier",
			desc = "+1 fort level on every province on the German border. Locks Mobile Reserve Doctrine.",
			column = "military",
			minutes = 3,
			requires = {
				{ "fra_defense_budget" },
			},
			exclusiveWith = { "fra_mobile_reserve" },
			effects = {
				{
					kind = "build",
					building = "fort",
					amount = 1,
					at = "border:DEU",
				},
			},
		},
		{
			id = "fra_mobile_reserve",
			name = "Mobile Reserve Doctrine",
			desc = "Unlocks the armored division template; 2 free armor brigades. Locks Fortified Frontier.",
			column = "military",
			minutes = 3,
			requires = {
				{ "fra_defense_budget" },
			},
			exclusiveWith = { "fra_fortified_frontier" },
			effects = {
				{
					kind = "unlock",
					unlock = "template:armored",
				},
				{
					kind = "units",
					unit = "armor",
					amount = 2,
					size = "brigade",
					at = "capital",
				},
			},
		},
		{
			id = "fra_seal_belgian_gap",
			name = "Seal the Belgian Gap",
			desc = "+1 fort level on every province on the Belgian border.",
			column = "military",
			minutes = 3,
			requires = {
				{ "fra_fortified_frontier" },
			},
			effects = {
				{
					kind = "build",
					building = "fort",
					amount = 1,
					at = "border:BEL",
				},
			},
		},
		{
			id = "fra_interval_artillery",
			name = "Interval Artillery",
			desc = "2 free artillery brigades; artillery in forts deals +15% damage.",
			column = "military",
			minutes = 3,
			requires = {
				{ "fra_seal_belgian_gap" },
			},
			effects = {
				{
					kind = "units",
					unit = "artillery",
					amount = 2,
					size = "brigade",
					at = "borders",
				},
				{
					kind = "modifier",
					stat = "damage_in_forts",
					amount = 15,
					scope = "artillery",
				},
			},
		},
		{
			id = "fra_armored_divisions",
			name = "Armored Divisions",
			desc = "A free general with a breakthrough trait; 1 free armored division.",
			column = "military",
			minutes = 3,
			requires = {
				{ "fra_mobile_reserve" },
			},
			effects = {
				{
					kind = "general",
					trait = "breakthrough",
				},
				{
					kind = "units",
					unit = "armor",
					amount = 1,
					size = "division",
					at = "capital",
				},
			},
		},
		{
			id = "fra_reserve_army_group",
			name = "Reserve Army Group",
			desc = "2 motorized divisions placed in Paris.",
			column = "military",
			minutes = 3,
			requires = {
				{ "fra_armored_divisions" },
			},
			effects = {
				{
					kind = "units",
					unit = "motorized",
					amount = 2,
					size = "division",
					at = "capital",
				},
			},
		},
		{
			id = "fra_med_squadron",
			name = "Mediterranean Squadron",
			desc = "+15% supremacy in western Mediterranean sea zones.",
			column = "military",
			minutes = 3,
			requires = {
				{ "fra_defense_budget" },
			},
			effects = {
				{
					kind = "modifier",
					stat = "naval_supremacy",
					amount = 15,
					scope = "region:western_mediterranean",
				},
			},
		},
		{
			id = "fra_army_of_africa",
			name = "Army of Africa",
			desc = "2 colonial divisions from North Africa join the home army.",
			column = "military",
			minutes = 3,
			requires = {
				{ "fra_defense_budget" },
			},
			effects = {
				{
					kind = "units",
					unit = "infantry",
					amount = 2,
					size = "division",
					at = "region:north_africa",
				},
			},
		},
		{
			id = "fra_entente_renewed",
			name = "Entente Renewed",
			desc = "Offers the UK a place in your faction, or a defensive pact if no faction exists.",
			column = "political",
			minutes = 3,
			requires = {
				{ "fra_defense_budget" },
			},
			parties = { "democratic" },
			effects = {
				{
					kind = "diplomacy",
					action = "offer_alliance",
					targets = { "GBR" },
				},
			},
		},
		{
			id = "fra_eastern_guarantees",
			name = "Eastern Guarantees",
			desc = "Free guarantees on Poland and Czechoslovakia. When either is attacked, your German-border divisions get +10% attack for 10 minutes.",
			column = "political",
			minutes = 3,
			requires = {
				{ "fra_entente_renewed" },
			},
			parties = { "democratic" },
			effects = {
				{
					kind = "diplomacy",
					action = "guarantee",
					targets = { "POL", "CZE" },
				},
				{
					kind = "special",
					special = "guarantee_response_bonus",
					amount = 10,
					minutes = 10,
				},
			},
		},
		{
			id = "fra_little_entente",
			name = "Support the Little Entente",
			desc = "Lend-lease to Czechoslovakia, Yugoslavia and Romania loses no efficiency.",
			column = "political",
			minutes = 3,
			requires = {
				{ "fra_eastern_guarantees" },
			},
			parties = { "democratic" },
			effects = {
				{
					kind = "special",
					special = "free_lend_lease",
					targets = { "CZE", "YUG", "ROU" },
				},
			},
		},
		{
			id = "fra_fight_on",
			name = "Fight On From Africa",
			desc = "If France capitulates, keep 50% of the navy and North Africa as a government in exile.",
			column = "political",
			minutes = 3,
			requires = {
				{ "fra_little_entente" },
			},
			parties = { "democratic" },
			effects = {
				{
					kind = "special",
					special = "fight_on_from_colonies",
					amount = 50,
				},
			},
		},
		{
			id = "fra_strong_arm",
			name = "Strong-Arm Government",
			desc = "Manpower pool +20% at once.",
			column = "political",
			minutes = 3,
			requires = {
				{ "fra_defense_budget" },
			},
			parties = { "fascist", "communist", "non_aligned" },
			effects = {
				{
					kind = "manpower",
					amount = 20,
				},
			},
		},
		{
			id = "fra_latin_bloc",
			name = "Latin Bloc",
			desc = "Offers non-aggression pacts to Italy and Spain.",
			column = "political",
			minutes = 3,
			requires = {
				{ "fra_strong_arm" },
			},
			parties = { "fascist", "communist", "non_aligned" },
			effects = {
				{
					kind = "diplomacy",
					action = "offer_non_aggression",
					targets = { "ITA", "ESP" },
				},
			},
		},
		{
			id = "fra_neutral_republic",
			name = "Neutral Republic",
			desc = "War goal justification against France takes twice as long for everyone.",
			column = "political",
			minutes = 3,
			requires = {
				{ "fra_latin_bloc" },
			},
			parties = { "fascist", "communist", "non_aligned" },
			effects = {
				{
					kind = "modifier",
					stat = "war_goal_time_against_us",
					amount = 100,
				},
			},
		},
		{
			id = "fra_unified_staff",
			name = "Unified Allied Staff",
			desc = "French and faction allied divisions in the same battle get +10% attack. Needs 2 of the 3 columns.",
			column = "capstone",
			minutes = 5,
			requires = {
				{ "fra_rearmament_credits" },
				{ "fra_interval_artillery", "fra_reserve_army_group" },
				{ "fra_fight_on", "fra_neutral_republic" },
			},
			requiresCount = 2,
			effects = {
				{
					kind = "modifier",
					stat = "allied_battle_attack",
					amount = 10,
				},
			},
		},
	},
}

return data
