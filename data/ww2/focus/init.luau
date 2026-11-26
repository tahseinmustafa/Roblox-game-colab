--!strict
-- WW2 national focus pack: parties, the shared tree, crisis and repeatable focuses, and flavor
-- trees by nation tag. Validated by src/shared/Content/FocusTree.luau (tests/specs/focus.luau).

local FocusTree = require(script.Parent.Parent.Parent.Shared.Content.FocusTree)
local Rules = require(script.Rules)

local pack: FocusTree.FocusPack = {
	parties = Rules.parties,
	switchCost = Rules.switchCost,
	shared = require(script.Shared),
	repeatables = Rules.repeatables,
	crisis = Rules.crisis,
	flavor = {
		DEU = require(script.Germany),
		GBR = require(script.UnitedKingdom),
		FRA = require(script.France),
		ITA = require(script.Italy),
	},
	-- The 1939 world map names Germany GER and the United Kingdom ENG.
	tagAliases = { GER = "DEU", ENG = "GBR" },
	-- Majors without a flavor tree yet (starting guesses; flavor trees come later).
	startingParties = { SOV = "communist", USA = "democratic", JAP = "fascist", CHI = "non_aligned" },
	-- Free divisions the playtest build can field (data/ww2/Units.luau templates). Mountain and
	-- paratrooper units are stand-ins as infantry until those templates exist.
	unitTemplates = {
		infantry = "infantry",
		mountain = "infantry",
		paratrooper = "infantry",
		garrison = "lineInfantry",
		motorized = "motorized",
		armor = "armored",
	},
}

return pack
