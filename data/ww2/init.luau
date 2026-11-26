--!strict
-- WW2 era pack, the launch era. Later eras (Modern, WW1) live beside it as data/<era>/ with the
-- same shape, so the engine stays era-agnostic (docs/design/01-overview-and-eras.md).

local Schema = require(script.Parent.Parent.Shared.Schema)

local pack: Schema.EraPack = {
	id = "ww2",
	name = "World War II",
	scenarios = {
		test = require(script.test) :: Schema.Scenario,
		sample = require(script.sample) :: Schema.Scenario,
	},
}

return pack
