--!strict
-- Shared research tree for every nation.
-- Design: docs/design/17-research-tree.md. Numbers are starting guesses for playtesting.

local ResearchTree = require(script.Parent.Parent.Parent.Shared.Content.ResearchTree)

local data: ResearchTree.Tree = {
	baseSlots = 3,
	maxSlots = 5,
	earlyPenalty = 0.5,
	timeBands = {
		{
			untilYear = 1938,
			minutes = 3,
		},
		{
			untilYear = 1941,
			minutes = 4,
		},
		{
			untilYear = 9999,
			minutes = 5,
		},
	},
	branches = {
		{
			id = "infantry",
			name = "Infantry and support",
		},
		{
			id = "armor",
			name = "Armor and motor",
		},
		{
			id = "industry",
			name = "Industry and logistics",
		},
		{
			id = "naval",
			name = "Naval",
		},
		{
			id = "air",
			name = "Air",
		},
	},
	techs = {
		{
			id = "infantry_kit_1",
			name = "Infantry Kit I",
			desc = "Starting infantry equipment.",
			branch = "infantry",
			year = 1936,
			startKnown = true,
			effects = {
				{
					kind = "unlock",
					unlock = "unit:infantry",
				},
			},
		},
		{
			id = "anti_tank_guns_1",
			name = "Anti-Tank Guns I",
			desc = "Unlocks anti-tank brigades.",
			branch = "infantry",
			year = 1936,
			effects = {
				{
					kind = "unlock",
					unlock = "unit:anti_tank",
				},
			},
		},
		{
			id = "support_weapons",
			name = "Support Weapons",
			desc = "Infantry soft attack +15%.",
			branch = "infantry",
			year = 1938,
			requires = { "infantry_kit_1" },
			effects = {
				{
					kind = "modifier",
					stat = "soft_attack",
					amount = 15,
					scope = "infantry",
				},
			},
		},
		{
			id = "anti_tank_guns_2",
			name = "Anti-Tank Guns II",
			desc = "Anti-tank piercing +25%.",
			branch = "infantry",
			year = 1939,
			requires = { "anti_tank_guns_1" },
			effects = {
				{
					kind = "modifier",
					stat = "piercing",
					amount = 25,
					scope = "anti_tank",
				},
			},
		},
		{
			id = "infantry_kit_2",
			name = "Infantry Kit II",
			desc = "Infantry soft attack +15%; infantry cost +10%.",
			branch = "infantry",
			year = 1940,
			requires = { "support_weapons" },
			effects = {
				{
					kind = "modifier",
					stat = "soft_attack",
					amount = 15,
					scope = "infantry",
				},
				{
					kind = "modifier",
					stat = "unit_cost",
					amount = 10,
					scope = "infantry",
				},
			},
		},
		{
			id = "specialist_infantry",
			name = "Specialist Infantry",
			desc = "Unlocks marine and paratrooper brigades.",
			branch = "infantry",
			year = 1940,
			requires = { "support_weapons" },
			effects = {
				{
					kind = "unlock",
					unlock = "unit:marine",
				},
				{
					kind = "unlock",
					unlock = "unit:paratrooper",
				},
			},
		},
		{
			id = "infantry_kit_3",
			name = "Infantry Kit III",
			desc = "Infantry soft attack +15%, hard attack +10%.",
			branch = "infantry",
			year = 1943,
			requires = { "infantry_kit_2" },
			effects = {
				{
					kind = "modifier",
					stat = "soft_attack",
					amount = 15,
					scope = "infantry",
				},
				{
					kind = "modifier",
					stat = "hard_attack",
					amount = 10,
					scope = "infantry",
				},
			},
		},
		{
			id = "light_armor",
			name = "Light Armor",
			desc = "Unlocks armor brigades. Majors start with it (scenario data).",
			branch = "armor",
			year = 1936,
			effects = {
				{
					kind = "unlock",
					unlock = "unit:armor",
				},
			},
		},
		{
			id = "motor_transport",
			name = "Motor Transport",
			desc = "Unlocks motorized brigades.",
			branch = "armor",
			year = 1936,
			startKnown = true,
			effects = {
				{
					kind = "unlock",
					unlock = "unit:motorized",
				},
			},
		},
		{
			id = "field_maintenance",
			name = "Field Maintenance",
			desc = "Armor reliability +15%.",
			branch = "armor",
			year = 1938,
			requires = { "light_armor" },
			effects = {
				{
					kind = "modifier",
					stat = "armor_reliability",
					amount = 15,
				},
			},
		},
		{
			id = "medium_armor",
			name = "Medium Armor",
			desc = "Armor generation 2: armor and hard attack +30%.",
			branch = "armor",
			year = 1939,
			requires = { "light_armor" },
			effects = {
				{
					kind = "modifier",
					stat = "armor_strength",
					amount = 30,
					scope = "armor",
				},
				{
					kind = "modifier",
					stat = "hard_attack",
					amount = 30,
					scope = "armor",
				},
			},
		},
		{
			id = "fuel_efficient_engines",
			name = "Fuel-Efficient Engines",
			desc = "Motorized and armor use 20% less fuel; Low Fuel penalty halved for them.",
			branch = "armor",
			year = 1939,
			requires = { "motor_transport" },
			effects = {
				{
					kind = "modifier",
					stat = "fuel_use",
					amount = -20,
					scope = "mobile",
				},
				{
					kind = "modifier",
					stat = "low_fuel_penalty",
					amount = -50,
					scope = "mobile",
				},
			},
		},
		{
			id = "mechanized_carriers",
			name = "Mechanized Carriers",
			desc = "Unlocks mechanized brigades.",
			branch = "armor",
			year = 1940,
			requires = { "motor_transport" },
			effects = {
				{
					kind = "unlock",
					unlock = "unit:mechanized",
				},
			},
		},
		{
			id = "heavy_armor",
			name = "Heavy Armor",
			desc = "Unlocks heavy armor brigades: slow, very high armor.",
			branch = "armor",
			year = 1942,
			requires = { "medium_armor" },
			effects = {
				{
					kind = "unlock",
					unlock = "unit:heavy_armor",
				},
			},
		},
		{
			id = "tank_hunters",
			name = "Tank Hunters",
			desc = "Unlocks self-propelled anti-tank.",
			branch = "armor",
			year = 1942,
			requires = { "medium_armor" },
			effects = {
				{
					kind = "unlock",
					unlock = "unit:self_propelled_at",
				},
			},
		},
		{
			id = "production_methods",
			name = "Production Methods",
			desc = "Production efficiency cap +10%.",
			branch = "industry",
			year = 1936,
			effects = {
				{
					kind = "modifier",
					stat = "production_efficiency_cap",
					amount = 10,
				},
			},
		},
		{
			id = "rail_engineering",
			name = "Rail Engineering",
			desc = "Rails build and repair 50% faster.",
			branch = "industry",
			year = 1937,
			effects = {
				{
					kind = "modifier",
					stat = "rail_build_speed",
					amount = 50,
				},
				{
					kind = "modifier",
					stat = "rail_repair_speed",
					amount = 50,
				},
			},
		},
		{
			id = "machine_tools",
			name = "Machine Tools",
			desc = "+10% IP per factory.",
			branch = "industry",
			year = 1939,
			requires = { "production_methods" },
			effects = {
				{
					kind = "modifier",
					stat = "ip_per_factory",
					amount = 10,
				},
			},
		},
		{
			id = "synthetic_fuel_chemistry",
			name = "Synthetic Fuel Chemistry",
			desc = "Any nation may build synthetic fuel plants.",
			branch = "industry",
			year = 1940,
			requires = { "production_methods" },
			effects = {
				{
					kind = "unlock",
					unlock = "feature:synthetic_fuel_plants",
				},
			},
		},
		{
			id = "dispersed_industry",
			name = "Dispersed Industry",
			desc = "Strategic bombing damage to factories -30%.",
			branch = "industry",
			year = 1941,
			requires = { "machine_tools" },
			effects = {
				{
					kind = "modifier",
					stat = "bombing_damage_taken",
					amount = -30,
				},
			},
		},
		{
			id = "flow_production",
			name = "Flow Production",
			desc = "+10% IP per factory.",
			branch = "industry",
			year = 1943,
			requires = { "machine_tools" },
			effects = {
				{
					kind = "modifier",
					stat = "ip_per_factory",
					amount = 10,
				},
			},
		},
		{
			id = "fleet_base",
			name = "Fleet Base",
			desc = "Destroyers, cruisers, battleships and submarines.",
			branch = "naval",
			year = 1936,
			startKnown = true,
			effects = {
				{
					kind = "unlock",
					unlock = "unit:destroyer",
				},
				{
					kind = "unlock",
					unlock = "unit:cruiser",
				},
				{
					kind = "unlock",
					unlock = "unit:battleship",
				},
				{
					kind = "unlock",
					unlock = "unit:submarine",
				},
			},
		},
		{
			id = "landing_craft",
			name = "Landing Craft",
			desc = "Invasion size 4 to 6 divisions.",
			branch = "naval",
			year = 1937,
			requires = { "fleet_base" },
			effects = {
				{
					kind = "special",
					special = "invasion_size",
					amount = 6,
				},
			},
		},
		{
			id = "naval_radar",
			name = "Naval Radar",
			desc = "Ships spot 25% better, so they count more toward supremacy.",
			branch = "naval",
			year = 1939,
			requires = { "fleet_base" },
			effects = {
				{
					kind = "modifier",
					stat = "spotting",
					amount = 25,
					scope = "ships",
				},
			},
		},
		{
			id = "carrier_operations",
			name = "Carrier Operations",
			desc = "Unlocks carriers.",
			branch = "naval",
			year = 1939,
			requires = { "fleet_base" },
			effects = {
				{
					kind = "unlock",
					unlock = "unit:carrier",
				},
				{
					kind = "unlock",
					unlock = "unit:light_carrier",
				},
			},
		},
		{
			id = "amphibious_assault",
			name = "Amphibious Assault Tactics",
			desc = "Invasion size 6 to 10; preparation -25%.",
			branch = "naval",
			year = 1941,
			requires = { "landing_craft" },
			effects = {
				{
					kind = "special",
					special = "invasion_size",
					amount = 10,
				},
				{
					kind = "modifier",
					stat = "invasion_prep",
					amount = -25,
				},
			},
		},
		{
			id = "anti_submarine_warfare",
			name = "Anti-Submarine Warfare",
			desc = "Convoy Escort fleets sink submarines 50% more often.",
			branch = "naval",
			year = 1941,
			requires = { "naval_radar" },
			effects = {
				{
					kind = "modifier",
					stat = "escort_sub_kills",
					amount = 50,
				},
			},
		},
		{
			id = "air_wing_base",
			name = "Air Wing Base",
			desc = "Fighters and tactical bombers.",
			branch = "air",
			year = 1936,
			startKnown = true,
			effects = {
				{
					kind = "unlock",
					unlock = "unit:fighter",
				},
				{
					kind = "unlock",
					unlock = "unit:tactical_bomber",
				},
			},
		},
		{
			id = "air_defense_radar",
			name = "Air Defense Radar",
			desc = "+20% air superiority in your own air regions.",
			branch = "air",
			year = 1938,
			requires = { "air_wing_base" },
			effects = {
				{
					kind = "modifier",
					stat = "air_superiority",
					amount = 20,
					scope = "home",
				},
			},
		},
		{
			id = "close_air_support",
			name = "Close Air Support",
			desc = "Unlocks the dive bomber; Ground Support +20%.",
			branch = "air",
			year = 1939,
			requires = { "air_wing_base" },
			effects = {
				{
					kind = "unlock",
					unlock = "unit:dive_bomber",
				},
				{
					kind = "modifier",
					stat = "ground_support_damage",
					amount = 20,
				},
			},
		},
		{
			id = "heavy_bombers",
			name = "Heavy Bombers",
			desc = "Unlocks strategic bombers.",
			branch = "air",
			year = 1941,
			requires = { "air_defense_radar" },
			effects = {
				{
					kind = "unlock",
					unlock = "unit:strategic_bomber",
				},
			},
		},
		{
			id = "fighter_gen_2",
			name = "Fighter Generation II",
			desc = "Fighter attack and speed +25%.",
			branch = "air",
			year = 1942,
			requires = { "air_defense_radar" },
			effects = {
				{
					kind = "modifier",
					stat = "fighter_strength",
					amount = 25,
				},
			},
		},
	},
}

return data
