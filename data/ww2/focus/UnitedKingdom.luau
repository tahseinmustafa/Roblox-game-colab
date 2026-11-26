--!strict
-- United Kingdom flavor focus tree.
-- Design: docs/design/16-focus-trees-majors.md. Numbers are starting guesses for playtesting.

local FocusTree = require(script.Parent.Parent.Parent.Parent.Shared.Content.FocusTree)

local data: FocusTree.Tree = {
	id = "gbr",
	name = "United Kingdom",
	kind = "flavor",
	nation = "GBR",
	historicalParty = "democratic",
	focuses = {
		{
			id = "gbr_white_paper",
			name = "Defence White Paper",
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
			id = "gbr_dispersed_factories",
			name = "Dispersed Factories",
			desc = "Factories in Britain take 50% less strategic bombing damage.",
			column = "industry",
			minutes = 3,
			requires = {
				{ "gbr_white_paper" },
			},
			effects = {
				{
					kind = "modifier",
					stat = "bombing_damage_taken",
					amount = -50,
					scope = "home",
				},
			},
		},
		{
			id = "gbr_imperial_trade",
			name = "Imperial Trade",
			desc = "+3 civilian factories.",
			column = "industry",
			minutes = 3,
			requires = {
				{ "gbr_dispersed_factories" },
			},
			effects = {
				{
					kind = "build",
					building = "civilian_factory",
					amount = 3,
					at = "home",
				},
			},
		},
		{
			id = "gbr_radar_chain",
			name = "Radar Chain",
			desc = "Enemy aircraft over Britain are always spotted; your fighters there count 20% more for air superiority. Locks Bomber Expansion.",
			column = "industry",
			minutes = 3,
			requires = {
				{ "gbr_imperial_trade" },
			},
			exclusiveWith = { "gbr_bomber_expansion" },
			effects = {
				{
					kind = "modifier",
					stat = "spotting",
					amount = 100,
					scope = "home_air",
				},
				{
					kind = "modifier",
					stat = "air_superiority",
					amount = 20,
					scope = "home",
				},
			},
		},
		{
			id = "gbr_bomber_expansion",
			name = "Bomber Expansion",
			desc = "1 free strategic bomber wing; strategic bombing +20% damage. Locks Radar Chain.",
			column = "industry",
			minutes = 3,
			requires = {
				{ "gbr_imperial_trade" },
			},
			exclusiveWith = { "gbr_radar_chain" },
			effects = {
				{
					kind = "units",
					unit = "strategic_bomber",
					amount = 1,
					size = "wing",
					at = "home",
				},
				{
					kind = "modifier",
					stat = "strategic_bombing_damage",
					amount = 20,
				},
			},
		},
		{
			id = "gbr_scientific_board",
			name = "Scientific Advisory Board",
			desc = "+1 research slot.",
			column = "industry",
			minutes = 3,
			requires = {
				{ "gbr_radar_chain", "gbr_bomber_expansion" },
			},
			effects = {
				{
					kind = "researchSlot",
					amount = 1,
				},
			},
		},
		{
			id = "gbr_atlantic_lifeline",
			name = "Atlantic Lifeline",
			desc = "Lend-lease you receive +25%; the first convoy losses each hour are halved.",
			column = "industry",
			minutes = 3,
			requires = {
				{ "gbr_scientific_board" },
			},
			effects = {
				{
					kind = "modifier",
					stat = "lend_lease_received",
					amount = 25,
				},
			},
		},
		{
			id = "gbr_home_fleet",
			name = "Home Fleet Concentration",
			desc = "Your ships count 15% more toward supremacy in the North Sea and the Channel.",
			column = "military",
			minutes = 3,
			requires = {
				{ "gbr_white_paper" },
			},
			effects = {
				{
					kind = "modifier",
					stat = "naval_supremacy",
					amount = 15,
					scope = "region:north_sea_channel",
				},
			},
		},
		{
			id = "gbr_marine_expansion",
			name = "Marine Expansion",
			desc = "Marine brigades unlocked; invasion preparation -30%.",
			column = "military",
			minutes = 3,
			requires = {
				{ "gbr_home_fleet" },
			},
			effects = {
				{
					kind = "unlock",
					unlock = "unit:marine",
				},
				{
					kind = "modifier",
					stat = "invasion_prep",
					amount = -30,
				},
			},
		},
		{
			id = "gbr_carrier_program",
			name = "Carrier Program",
			desc = "1 free carrier. Locks Battle Line Refit.",
			column = "military",
			minutes = 3,
			requires = {
				{ "gbr_marine_expansion" },
			},
			exclusiveWith = { "gbr_battle_line_refit" },
			effects = {
				{
					kind = "units",
					unit = "carrier",
					amount = 1,
					size = "ship",
					at = "home",
				},
			},
		},
		{
			id = "gbr_battle_line_refit",
			name = "Battle Line Refit",
			desc = "Battleships on Invasion Support give twice the shore bombardment penalty. Locks Carrier Program.",
			column = "military",
			minutes = 3,
			requires = {
				{ "gbr_marine_expansion" },
			},
			exclusiveWith = { "gbr_carrier_program" },
			effects = {
				{
					kind = "modifier",
					stat = "shore_bombardment",
					amount = 100,
				},
			},
		},
		{
			id = "gbr_commando_raids",
			name = "Commando Raids",
			desc = "Single-division invasions need 40% supremacy instead of 60%.",
			column = "military",
			minutes = 3,
			requires = {
				{ "gbr_carrier_program", "gbr_battle_line_refit" },
			},
			effects = {
				{
					kind = "modifier",
					stat = "invasion_supremacy_needed",
					amount = -20,
					scope = "single_division",
				},
			},
		},
		{
			id = "gbr_desert_force",
			name = "Western Desert Force",
			desc = "A free general with a desert trait and 2 motorized divisions in Egypt.",
			column = "military",
			minutes = 3,
			requires = {
				{ "gbr_white_paper" },
			},
			effects = {
				{
					kind = "general",
					trait = "desert_fox",
				},
				{
					kind = "units",
					unit = "motorized",
					amount = 2,
					size = "division",
					at = "region:egypt",
				},
			},
		},
		{
			id = "gbr_guarantee_policy",
			name = "Guarantee Policy",
			desc = "Guarantees of independence are instant and free.",
			column = "political",
			minutes = 3,
			requires = {
				{ "gbr_white_paper" },
			},
			parties = { "democratic" },
			effects = {
				{
					kind = "modifier",
					stat = "guarantee_cost",
					amount = -100,
				},
			},
		},
		{
			id = "gbr_allied_command",
			name = "Allied Command",
			desc = "Creates the Allies. Members' ships on Invasion Support count for every member's invasions.",
			column = "political",
			minutes = 3,
			requires = {
				{ "gbr_guarantee_policy" },
			},
			parties = { "democratic" },
			faction = true,
			effects = {
				{
					kind = "diplomacy",
					action = "create_faction",
					scope = "allies",
				},
				{
					kind = "special",
					special = "shared_invasion_support",
				},
			},
		},
		{
			id = "gbr_empire_answers",
			name = "The Empire Answers",
			desc = "AI dominions (Canada, Australia, India, South Africa) each send 1 division.",
			column = "political",
			minutes = 3,
			requires = {
				{ "gbr_allied_command" },
			},
			parties = { "democratic" },
			effects = {
				{
					kind = "special",
					special = "dominion_divisions",
					amount = 4,
				},
			},
		},
		{
			id = "gbr_transatlantic_appeal",
			name = "Transatlantic Appeal",
			desc = "With a US player, lend-lease between you loses no efficiency. With an AI US, it sends 2 IP per hour.",
			column = "political",
			minutes = 3,
			requires = {
				{ "gbr_empire_answers" },
			},
			parties = { "democratic" },
			effects = {
				{
					kind = "special",
					special = "us_lend_lease",
					amount = 2,
				},
			},
		},
		{
			id = "gbr_emergency_cabinet",
			name = "National Emergency Cabinet",
			desc = "Manpower pool +20% at once.",
			column = "political",
			minutes = 3,
			requires = {
				{ "gbr_white_paper" },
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
			id = "gbr_splendid_isolation",
			name = "Splendid Isolation",
			desc = "+15% supremacy in home sea zones while not in a faction.",
			column = "political",
			minutes = 3,
			requires = {
				{ "gbr_emergency_cabinet" },
			},
			parties = { "fascist", "communist", "non_aligned" },
			effects = {
				{
					kind = "modifier",
					stat = "naval_supremacy",
					amount = 15,
					scope = "home_sea_outside_faction",
				},
			},
		},
		{
			id = "gbr_imperial_federation",
			name = "Imperial Federation",
			desc = "Creates a custom faction with the AI dominions.",
			column = "political",
			minutes = 3,
			requires = {
				{ "gbr_splendid_isolation" },
			},
			parties = { "fascist", "communist", "non_aligned" },
			effects = {
				{
					kind = "diplomacy",
					action = "create_faction",
					scope = "custom",
				},
				{
					kind = "diplomacy",
					action = "invite_to_faction",
					targets = { "CAN", "AUS", "IND", "ZAF" },
				},
			},
		},
		{
			id = "gbr_second_front",
			name = "Second Front Planning",
			desc = "Invasions may land on 2 adjacent coastal provinces at once; preparation -25%. Needs 2 of the 3 columns.",
			column = "capstone",
			minutes = 5,
			requires = {
				{ "gbr_atlantic_lifeline" },
				{ "gbr_commando_raids" },
				{ "gbr_transatlantic_appeal", "gbr_imperial_federation" },
			},
			requiresCount = 2,
			effects = {
				{
					kind = "unlock",
					unlock = "feature:dual_landing",
				},
				{
					kind = "modifier",
					stat = "invasion_prep",
					amount = -25,
				},
			},
		},
	},
}

return data
