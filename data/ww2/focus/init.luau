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
}

return pack
