--!strict
-- Parties, party switching cost, repeatable and crisis focuses.
-- Design: docs/design/15-national-focus.md. Numbers are starting guesses for playtesting.

local FocusTree = require(script.Parent.Parent.Parent.Parent.Shared.Content.FocusTree)

local parties: { FocusTree.Party } = {
	{
		id = "democratic",
		name = "Democratic",
		rule = "War goals take twice as long unless the target is already at war.",
		faction = "allies",
		effects = {
			{
				kind = "modifier",
				stat = "war_goal_time",
				amount = 100,
				scope = "target_at_peace",
			},
		},
	},
	{
		id = "fascist",
		name = "Fascist",
		rule = "War goals take half as long. Democracies can declare war on you without a war goal.",
		faction = "axis",
		effects = {
			{
				kind = "modifier",
				stat = "war_goal_time",
				amount = -50,
			},
			{
				kind = "modifier",
				stat = "war_goal_time_against_us",
				amount = -100,
				scope = "democratic",
			},
		},
	},
	{
		id = "communist",
		name = "Communist",
		rule = "Manpower pool grows 15% faster.",
		faction = "comintern",
		effects = {
			{
				kind = "modifier",
				stat = "manpower_growth",
				amount = 15,
			},
		},
	},
	{
		id = "non_aligned",
		name = "Non-aligned",
		rule = "Cannot declare a war first. Non-aggression pacts are instant. Can join any faction once at war.",
		effects = {
			{
				kind = "special",
				special = "neutral_rules",
			},
		},
	},
}

local switchCost: FocusTree.SwitchCost = {
	politicalPower = 120,
	outputPenalty = 25,
	penaltyMinutes = 5,
	delayMinutes = 2,
	cooldownMinutes = 20,
}

local repeatables: { FocusTree.Focus } = {
	{
		id = "rep_expand_industry",
		name = "Expand Industry",
		desc = "+1 military factory. Repeatable.",
		column = "repeatable",
		minutes = 3,
		requires = {
			{ "sh_war_footing" },
		},
		effects = {
			{
				kind = "build",
				building = "military_factory",
				amount = 1,
				at = "home",
			},
		},
	},
	{
		id = "rep_call_up_reserves",
		name = "Call Up Reserves",
		desc = "Manpower pool +5%. Repeatable.",
		column = "repeatable",
		minutes = 3,
		requires = {
			{ "sh_war_footing" },
		},
		effects = {
			{
				kind = "manpower",
				amount = 5,
			},
		},
	},
	{
		id = "rep_officer_exercises",
		name = "Officer Exercises",
		desc = "One chosen general +1 skill point (max 5). Repeatable.",
		column = "repeatable",
		minutes = 3,
		requires = {
			{ "sh_war_footing" },
		},
		effects = {
			{
				kind = "generalSkill",
				stat = "any",
				amount = 1,
				scope = "one",
			},
		},
	},
}

local crisis: { FocusTree.CrisisFocus } = {
	{
		id = "cr_last_line",
		name = "Last Line at the Capital",
		desc = "2 free garrison divisions that cannot leave the capital region.",
		seconds = 45,
		trigger = "capital_threatened",
		effects = {
			{
				kind = "units",
				unit = "garrison",
				amount = 2,
				size = "division",
				at = "capital_region",
			},
		},
	},
	{
		id = "cr_fuel_rationing",
		name = "Fuel Rationing",
		desc = "Fuel status counts as Low for 5 minutes.",
		seconds = 45,
		trigger = "fuel_critical",
		effects = {
			{
				kind = "special",
				special = "fuel_floor_low",
				minutes = 5,
			},
		},
	},
	{
		id = "cr_coastal_alarm",
		name = "Coastal Alarm",
		desc = "+1 coastal fort level in 3 coastal provinces you choose.",
		seconds = 45,
		trigger = "invasion_spotted",
		effects = {
			{
				kind = "build",
				building = "coastal_fort",
				amount = 3,
				at = "coast",
			},
		},
	},
	{
		id = "cr_answer_the_call",
		name = "Answer the Call",
		desc = "Your volunteer or expeditionary divisions may deploy once directly to the ally's capital.",
		seconds = 45,
		trigger = "ally_surrender_half",
		effects = {
			{
				kind = "special",
				special = "deploy_to_ally_capital",
			},
		},
	},
}

return {
	parties = parties,
	switchCost = switchCost,
	repeatables = repeatables,
	crisis = crisis,
}
