--!strict
-- WW2 era pack, the launch era. Later eras (Modern, WW1) live beside it as data/<era>/ with the
-- same shape, so the engine stays era-agnostic (docs/design/01-overview-and-eras.md).

local Schema = require(script.Parent.Parent.Shared.Schema)

local Units = require(script.Units)

local pack: Schema.EraPack = {
	id = "ww2",
	name = "World War II",
	brigades = Units.brigades,
	templates = Units.templates,
	landRules = require(script.Rules),
	-- Mostly infantry with a few faster divisions, so every front has a breakthrough force.
	startingArmy = {
		"infantry",
		"lineInfantry",
		"infantry",
		"motorized",
		"infantryTank",
		"infantry",
		"armored",
	},
	scenarios = {
		test = require(script.test) :: Schema.Scenario,
		sample = require(script.sample) :: Schema.Scenario,
		world = require(script.world) :: Schema.Scenario,
	},
}

return pack
