--!strict
-- Shared national focus tree: every nation, party column swaps with party.
-- Design: docs/design/15-national-focus.md. Numbers are starting guesses for playtesting.

local FocusTree = require(script.Parent.Parent.Parent.Parent.Shared.Content.FocusTree)

local data: FocusTree.Tree = {
	id = "shared",
	name = "National focus",
	kind = "shared",
	focuses = {
		{
			id = "sh_cabinet_formed",
			name = "Cabinet Formed",
			desc = "Unlocks the custom division template slot and your party column.",
			column = "root",
			minutes = 1,
			effects = {
				{
					kind = "unlock",
					unlock = "feature:custom_template",
				},
				{
					kind = "unlock",
					unlock = "feature:party_column",
				},
			},
		},
		{
			id = "sh_factory_census",
			name = "Factory Census",
			desc = "+2 civilian factories in the capital region.",
			column = "industry",
			minutes = 3,
			requires = {
				{ "sh_cabinet_formed" },
			},
			effects = {
				{
					kind = "build",
					building = "civilian_factory",
					amount = 2,
					at = "capital_region",
				},
			},
		},
		{
			id = "sh_guns_first",
			name = "Guns First",
			desc = "+3 military factories. Locks National Rail Plan.",
			column = "industry",
			minutes = 3,
			requires = {
				{ "sh_factory_census" },
			},
			exclusiveWith = { "sh_national_rail_plan" },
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
			id = "sh_national_rail_plan",
			name = "National Rail Plan",
			desc = "+1 rail level from the capital to every land border; captured rails repair 50% faster. Locks Guns First.",
			column = "industry",
			minutes = 3,
			requires = {
				{ "sh_factory_census" },
			},
			exclusiveWith = { "sh_guns_first" },
			effects = {
				{
					kind = "build",
					building = "rail",
					amount = 1,
					at = "borders",
				},
				{
					kind = "modifier",
					stat = "rail_repair_speed",
					amount = 50,
				},
			},
		},
		{
			id = "sh_coal_to_oil",
			name = "Coal-to-Oil Plant",
			desc = "Builds a synthetic fuel plant in the capital region. It counts as one oil province for Fuel status.",
			column = "industry",
			minutes = 3,
			requires = {
				{ "sh_guns_first", "sh_national_rail_plan" },
			},
			effects = {
				{
					kind = "build",
					building = "synthetic_fuel_plant",
					amount = 1,
					at = "capital_region",
				},
			},
		},
		{
			id = "sh_staff_college",
			name = "Staff College",
			desc = "A free general. Pick 1 of 3 starting traits.",
			column = "military",
			minutes = 3,
			requires = {
				{ "sh_cabinet_formed" },
			},
			effects = {
				{
					kind = "general",
					trait = "pick_one",
					amount = 3,
				},
			},
		},
		{
			id = "sh_motor_pool",
			name = "Motor Pool",
			desc = "4 free motorized brigades; motorized brigades cost 25% less IP for 10 minutes. Locks Tank School.",
			column = "military",
			minutes = 3,
			requires = {
				{ "sh_staff_college" },
			},
			exclusiveWith = { "sh_tank_school" },
			effects = {
				{
					kind = "units",
					unit = "motorized",
					amount = 4,
					size = "brigade",
					at = "capital",
				},
				{
					kind = "modifier",
					stat = "unit_cost",
					amount = -25,
					scope = "motorized",
					minutes = 10,
				},
			},
		},
		{
			id = "sh_tank_school",
			name = "Tank School",
			desc = "2 free armor brigades; armor reliability +10%. Locks Motor Pool.",
			column = "military",
			minutes = 3,
			requires = {
				{ "sh_staff_college" },
			},
			exclusiveWith = { "sh_motor_pool" },
			effects = {
				{
					kind = "units",
					unit = "armor",
					amount = 2,
					size = "brigade",
					at = "capital",
				},
				{
					kind = "modifier",
					stat = "armor_reliability",
					amount = 10,
				},
			},
		},
		{
			id = "sh_field_maneuvers",
			name = "Field Maneuvers",
			desc = "+1 Planning for every current general (max 5).",
			column = "military",
			minutes = 3,
			requires = {
				{ "sh_motor_pool", "sh_tank_school" },
			},
			effects = {
				{
					kind = "generalSkill",
					stat = "planning",
					amount = 1,
					scope = "all",
				},
			},
		},
		{
			id = "dem_allied_liaison",
			name = "Allied Liaison Office",
			desc = "Guarantees of independence are instant and free; lend-lease you send arrives at +25% value.",
			column = "political",
			minutes = 3,
			requires = {
				{ "sh_cabinet_formed" },
			},
			parties = { "democratic" },
			effects = {
				{
					kind = "modifier",
					stat = "guarantee_cost",
					amount = -100,
				},
				{
					kind = "modifier",
					stat = "lend_lease_value",
					amount = 25,
				},
			},
		},
		{
			id = "dem_science_council",
			name = "Science Council",
			desc = "+1 research slot.",
			column = "political",
			minutes = 3,
			requires = {
				{ "dem_allied_liaison" },
			},
			parties = { "democratic" },
			effects = {
				{
					kind = "researchSlot",
					amount = 1,
				},
			},
		},
		{
			id = "dem_coastal_air_patrols",
			name = "Coastal Air Patrols",
			desc = "Aircraft over your home sea zones count 25% more toward naval supremacy.",
			column = "political",
			minutes = 3,
			requires = {
				{ "dem_science_council" },
			},
			parties = { "democratic" },
			effects = {
				{
					kind = "modifier",
					stat = "air_supremacy_share",
					amount = 25,
					scope = "home_sea",
				},
			},
		},
		{
			id = "dem_volunteer_corps",
			name = "Volunteer Corps",
			desc = "Send up to 2 divisions as volunteers to a faction member at war, even while you are at peace.",
			column = "political",
			minutes = 3,
			requires = {
				{ "dem_coastal_air_patrols" },
			},
			parties = { "democratic" },
			effects = {
				{
					kind = "unlock",
					unlock = "feature:volunteers",
				},
			},
		},
		{
			id = "fas_grievance_campaign",
			name = "Grievance Campaign",
			desc = "War goal justification takes a further 30% less time.",
			column = "political",
			minutes = 3,
			requires = {
				{ "sh_cabinet_formed" },
			},
			parties = { "fascist" },
			effects = {
				{
					kind = "modifier",
					stat = "war_goal_time",
					amount = -30,
				},
			},
		},
		{
			id = "fas_emergency_call_up",
			name = "Emergency Call-Up",
			desc = "Manpower pool +25% at once; factory output -5% for 10 minutes.",
			column = "political",
			minutes = 3,
			requires = {
				{ "fas_grievance_campaign" },
			},
			parties = { "fascist" },
			effects = {
				{
					kind = "manpower",
					amount = 25,
				},
				{
					kind = "modifier",
					stat = "factory_output",
					amount = -5,
					minutes = 10,
				},
			},
		},
		{
			id = "fas_spearhead_orders",
			name = "Spearhead Orders",
			desc = "Motorized and armor deal +10% damage while attacking along an offensive arrow.",
			column = "political",
			minutes = 3,
			requires = {
				{ "fas_emergency_call_up" },
			},
			parties = { "fascist" },
			effects = {
				{
					kind = "modifier",
					stat = "damage_on_arrows",
					amount = 10,
					scope = "mobile",
				},
			},
		},
		{
			id = "fas_occupation_authority",
			name = "Occupation Authority",
			desc = "Captured factories start working at 50% at once.",
			column = "political",
			minutes = 3,
			requires = {
				{ "fas_spearhead_orders" },
			},
			parties = { "fascist" },
			effects = {
				{
					kind = "special",
					special = "occupation_authority",
					amount = 50,
				},
			},
		},
		{
			id = "com_planning_bureau",
			name = "Planning Bureau",
			desc = "Production line efficiency grows twice as fast.",
			column = "political",
			minutes = 3,
			requires = {
				{ "sh_cabinet_formed" },
			},
			parties = { "communist" },
			effects = {
				{
					kind = "modifier",
					stat = "production_efficiency_growth",
					amount = 100,
				},
			},
		},
		{
			id = "com_partisan_networks",
			name = "Partisan Networks",
			desc = "Provinces you lost give the enemy -25% supply and a small hourly chance to cut a rail.",
			column = "political",
			minutes = 3,
			requires = {
				{ "com_planning_bureau" },
			},
			parties = { "communist" },
			effects = {
				{
					kind = "special",
					special = "partisan_networks",
					amount = 25,
				},
			},
		},
		{
			id = "com_commissar_system",
			name = "Commissar System",
			desc = "Divisions recover organization 20% faster after a battle.",
			column = "political",
			minutes = 3,
			requires = {
				{ "com_partisan_networks" },
			},
			parties = { "communist" },
			effects = {
				{
					kind = "modifier",
					stat = "org_recovery",
					amount = 20,
				},
			},
		},
		{
			id = "com_fraternal_advisers",
			name = "Fraternal Advisers",
			desc = "Faction members research techs you already know 10% faster.",
			column = "political",
			minutes = 3,
			requires = {
				{ "com_commissar_system" },
			},
			parties = { "communist" },
			effects = {
				{
					kind = "special",
					special = "fraternal_advisers",
					amount = 10,
				},
			},
		},
		{
			id = "nal_armed_neutrality",
			name = "Armed Neutrality",
			desc = "Border forts build 50% faster.",
			column = "political",
			minutes = 3,
			requires = {
				{ "sh_cabinet_formed" },
			},
			parties = { "non_aligned" },
			effects = {
				{
					kind = "modifier",
					stat = "fort_build_speed",
					amount = 50,
					scope = "borders",
				},
			},
		},
		{
			id = "nal_open_markets",
			name = "Open Markets",
			desc = "+10% IP while at peace; you may receive lend-lease from any side.",
			column = "political",
			minutes = 3,
			requires = {
				{ "nal_armed_neutrality" },
			},
			parties = { "non_aligned" },
			effects = {
				{
					kind = "modifier",
					stat = "ip_at_peace",
					amount = 10,
				},
				{
					kind = "special",
					special = "open_markets",
				},
			},
		},
		{
			id = "nal_highland_battalions",
			name = "Highland Battalions",
			desc = "Mountain brigades unlocked; 1 free mountain division.",
			column = "political",
			minutes = 3,
			requires = {
				{ "nal_open_markets" },
			},
			parties = { "non_aligned" },
			effects = {
				{
					kind = "unlock",
					unlock = "unit:mountain",
				},
				{
					kind = "units",
					unit = "mountain",
					amount = 1,
					size = "division",
					at = "capital",
				},
			},
		},
		{
			id = "nal_courted_by_all",
			name = "Courted by All",
			desc = "When you first join a faction, gain +4 military factories at once.",
			column = "political",
			minutes = 3,
			requires = {
				{ "nal_highland_battalions" },
			},
			parties = { "non_aligned" },
			effects = {
				{
					kind = "special",
					special = "courted_by_all",
					amount = 4,
				},
			},
		},
		{
			id = "sh_war_footing",
			name = "War Footing",
			desc = "+10% factory output for the rest of the match. Unlocks repeatable focuses. Needs 2 of the 3 columns.",
			column = "capstone",
			minutes = 5,
			requires = {
				{ "sh_coal_to_oil" },
				{ "sh_field_maneuvers" },
				{
					"dem_volunteer_corps",
					"fas_occupation_authority",
					"com_fraternal_advisers",
					"nal_courted_by_all",
				},
			},
			requiresCount = 2,
			effects = {
				{
					kind = "modifier",
					stat = "factory_output",
					amount = 10,
				},
				{
					kind = "unlock",
					unlock = "feature:repeatables",
				},
			},
		},
	},
}

return data
