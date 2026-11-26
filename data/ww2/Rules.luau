--!strict
-- WW2 land rules. Starting guesses for playtesting; tune with tests/balance.luau.

local Schema = require(script.Parent.Parent.Parent.Shared.Schema)

local rules: Schema.LandRules = {
	terrain = {
		plains = { move = 1.0, width = 30, attack = 0, armorAttack = 0 },
		desert = { move = 1.1, width = 30, attack = 0, armorAttack = 0 },
		forest = { move = 1.3, width = 25, attack = -0.15, armorAttack = -0.3 },
		hills = { move = 1.4, width = 25, attack = -0.25, armorAttack = -0.3 },
		urban = { move = 1.2, width = 25, attack = -0.3, armorAttack = -0.5 },
		marsh = { move = 1.8, width = 20, attack = -0.4, armorAttack = -0.6 },
		mountain = { move = 2.0, width = 20, attack = -0.5, armorAttack = -0.6 },
	},
	pixelsPerHour = 2.5,
	infrastructureSpeed = 0.06,
	riverMove = 1.5,
	riverAttack = -0.3,
	hitChanceBelowDefense = 0.1,
	hitChanceAboveDefense = 0.4,
	strengthDamagePerHit = 0.12,
	organizationDamagePerHit = 0.35,
	armorDamageTaken = 0.5,
	armorDamageDealt = 1.25,
	organizationRecovery = 0.03,
	reinforcement = 0.01,
	strainedAttack = -0.25,
	cutOrganizationLoss = 0.05,
	supplyHubMinVictoryPoints = 3,
	supplyRange = 5,
	supplyHopCost = { 1, 0.75, 0.5, 0.35 },
	overrunMinSpeed = 1.5,
	overrunOrganization = 0.1,
	capitulationThreshold = 0.8,
	puppetScoreShare = 1,
	allyScoreShare = 0.5,
	winScoreShare = 0.5,
}

return rules
