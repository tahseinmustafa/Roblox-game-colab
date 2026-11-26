--!strict
-- Germany flavor focus tree.
-- Design: docs/design/16-focus-trees-majors.md. Numbers are starting guesses for playtesting.

local FocusTree = require(script.Parent.Parent.Parent.Parent.Shared.Content.FocusTree)

local data: FocusTree.Tree = {
	id = "deu",
	name = "Germany",
	kind = "flavor",
	nation = "DEU",
	historicalParty = "fascist",
	focuses = {
		{
			id = "deu_treaty_limits",
			name = "Tear Up the Treaty Limits",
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
			id = "deu_rail_grid",
			name = "Strategic Rail Grid",
			desc = "+1 rail level on every rail in home territory.",
			column = "industry",
			minutes = 3,
			requires = {
				{ "deu_treaty_limits" },
			},
			effects = {
				{
					kind = "build",
					building = "rail",
					amount = 1,
					at = "home",
				},
			},
		},
		{
			id = "deu_coal_hydrogenation",
			name = "Coal Hydrogenation Works",
			desc = "2 synthetic fuel plants, each counting as an oil province. Locks Romanian Oil Agreement.",
			column = "industry",
			minutes = 3,
			requires = {
				{ "deu_rail_grid" },
			},
			exclusiveWith = { "deu_romanian_oil" },
			effects = {
				{
					kind = "build",
					building = "synthetic_fuel_plant",
					amount = 2,
					at = "home",
				},
			},
		},
		{
			id = "deu_romanian_oil",
			name = "Romanian Oil Agreement",
			desc = "Fuel status +1 step while Romania is not at war with you. Locks Coal Hydrogenation Works.",
			column = "industry",
			minutes = 3,
			requires = {
				{ "deu_rail_grid" },
			},
			exclusiveWith = { "deu_coal_hydrogenation" },
			effects = {
				{
					kind = "special",
					special = "fuel_from_oil_deal",
					target = "ROU",
					amount = 1,
				},
			},
		},
		{
			id = "deu_armaments_ministry",
			name = "Armaments Ministry",
			desc = "New production lines start at 50% efficiency.",
			column = "industry",
			minutes = 3,
			requires = {
				{ "deu_coal_hydrogenation", "deu_romanian_oil" },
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
			id = "deu_research_institutes",
			name = "Research Institutes",
			desc = "+1 research slot.",
			column = "industry",
			minutes = 3,
			requires = {
				{ "deu_armaments_ministry" },
			},
			effects = {
				{
					kind = "researchSlot",
					amount = 1,
				},
			},
		},
		{
			id = "deu_wartime_output",
			name = "Wartime Output Drive",
			desc = "+3 military factories. Needs a war with a major.",
			column = "industry",
			minutes = 3,
			requires = {
				{ "deu_research_institutes" },
			},
			condition = "at_war_with_major",
			effects = {
				{
					kind = "build",
					building = "military_factory",
					amount = 3,
					at = "home",
				},
			},
		},
		{
			id = "deu_armor_inspectorate",
			name = "Armor Inspectorate",
			desc = "Unlocks the armored division template; 2 free armor brigades.",
			column = "military",
			minutes = 3,
			requires = {
				{ "deu_treaty_limits" },
			},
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
			id = "deu_air_ground",
			name = "Air-Ground Coordination",
			desc = "Ground support deals +20% damage for armies with a general. Locks Early Mechanization.",
			column = "military",
			minutes = 3,
			requires = {
				{ "deu_armor_inspectorate" },
			},
			exclusiveWith = { "deu_early_mechanization" },
			effects = {
				{
					kind = "modifier",
					stat = "ground_support_damage",
					amount = 20,
				},
			},
		},
		{
			id = "deu_early_mechanization",
			name = "Early Mechanization",
			desc = "Mechanized brigades unlock one research tier early. Locks Air-Ground Coordination.",
			column = "military",
			minutes = 3,
			requires = {
				{ "deu_armor_inspectorate" },
			},
			exclusiveWith = { "deu_air_ground" },
			effects = {
				{
					kind = "unlock",
					unlock = "unit:mechanized",
				},
			},
		},
		{
			id = "deu_mission_orders",
			name = "Mission Orders",
			desc = "Armor and motorized move 10% faster along offensive arrows.",
			column = "military",
			minutes = 3,
			requires = {
				{ "deu_air_ground", "deu_early_mechanization" },
			},
			effects = {
				{
					kind = "modifier",
					stat = "speed_on_arrows",
					amount = 10,
					scope = "mobile",
				},
			},
		},
		{
			id = "deu_airborne_corps",
			name = "Airborne Corps",
			desc = "Paratroopers unlocked; 1 free paratrooper division.",
			column = "military",
			minutes = 3,
			requires = {
				{ "deu_mission_orders" },
			},
			effects = {
				{
					kind = "unlock",
					unlock = "unit:paratrooper",
				},
				{
					kind = "units",
					unit = "paratrooper",
					amount = 1,
					size = "division",
					at = "capital",
				},
			},
		},
		{
			id = "deu_wolfpack_command",
			name = "Wolfpack Command",
			desc = "Submarines on Convoy Raid sink 25% of lend-lease crossing their sea zone.",
			column = "military",
			minutes = 3,
			requires = {
				{ "deu_treaty_limits" },
			},
			effects = {
				{
					kind = "special",
					special = "wolfpack_lend_lease_raid",
					amount = 25,
				},
			},
		},
		{
			id = "deu_union_austria",
			name = "Union with Austria",
			desc = "Instant war goal on Austria. If Austria is AI-held and unguaranteed for 2 minutes, it joins peacefully.",
			column = "political",
			minutes = 3,
			requires = {
				{ "deu_treaty_limits" },
			},
			parties = { "fascist" },
			effects = {
				{
					kind = "warGoal",
					target = "AUT",
					instant = true,
				},
				{
					kind = "diplomacy",
					action = "peaceful_annex",
					targets = { "AUT" },
				},
			},
		},
		{
			id = "deu_sudeten_ultimatum",
			name = "Sudeten Ultimatum",
			desc = "War goal on Czechoslovakia. If no guarantee answers in 2 minutes, gain its border provinces and forts.",
			column = "political",
			minutes = 3,
			requires = {
				{ "deu_union_austria" },
			},
			parties = { "fascist" },
			effects = {
				{
					kind = "warGoal",
					target = "CZE",
				},
				{
					kind = "diplomacy",
					action = "cede_border_provinces",
					targets = { "CZE" },
				},
			},
		},
		{
			id = "deu_eastern_pact",
			name = "Eastern Pact",
			desc = "Offer the USSR a non-aggression pact. If accepted, both get a war goal on Poland.",
			column = "political",
			minutes = 3,
			requires = {
				{ "deu_sudeten_ultimatum" },
			},
			parties = { "fascist" },
			effects = {
				{
					kind = "diplomacy",
					action = "offer_non_aggression",
					targets = { "SOV" },
				},
				{
					kind = "warGoal",
					target = "POL",
				},
			},
		},
		{
			id = "deu_axis_charter",
			name = "Axis Charter",
			desc = "Creates the Axis. Members share spotting and get +10% supply in each other's territory.",
			column = "political",
			minutes = 3,
			requires = {
				{ "deu_eastern_pact" },
			},
			parties = { "fascist" },
			faction = true,
			effects = {
				{
					kind = "diplomacy",
					action = "create_faction",
					scope = "axis",
				},
				{
					kind = "special",
					special = "shared_spotting",
				},
				{
					kind = "modifier",
					stat = "supply",
					amount = 10,
					scope = "faction_territory",
				},
			},
		},
		{
			id = "deu_parliament_restored",
			name = "Parliament Restored",
			desc = "+2 civilian factories; Germany may join the Allies.",
			column = "political",
			minutes = 3,
			requires = {
				{ "deu_treaty_limits" },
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
			id = "deu_western_settlement",
			name = "Western Settlement",
			desc = "Offers non-aggression pacts to France and the UK.",
			column = "political",
			minutes = 3,
			requires = {
				{ "deu_parliament_restored" },
			},
			parties = { "democratic", "communist", "non_aligned" },
			effects = {
				{
					kind = "diplomacy",
					action = "offer_non_aggression",
					targets = { "FRA", "GBR" },
				},
			},
		},
		{
			id = "deu_central_league",
			name = "Central European League",
			desc = "Creates a custom faction and invites Austria, Czechoslovakia and Hungary.",
			column = "political",
			minutes = 3,
			requires = {
				{ "deu_western_settlement" },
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
					targets = { "AUT", "CZE", "HUN" },
				},
			},
		},
		{
			id = "deu_encirclement_doctrine",
			name = "Encirclement Doctrine",
			desc = "Enemy divisions you encircle lose organization twice as fast. Needs 2 of the 3 columns.",
			column = "capstone",
			minutes = 5,
			requires = {
				{ "deu_wartime_output" },
				{ "deu_airborne_corps" },
				{ "deu_axis_charter", "deu_central_league" },
			},
			requiresCount = 2,
			effects = {
				{
					kind = "modifier",
					stat = "encircled_org_loss",
					amount = 100,
				},
			},
		},
	},
}

return data
