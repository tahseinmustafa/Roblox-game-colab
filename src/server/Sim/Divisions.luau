--!strict
-- Division stats derived from a template of brigades (docs/design/03-land-combat.md#divisions).

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Schema = require(ReplicatedStorage.Shared.Schema)

export type Stats = {
	speed: number,
	softAttack: number,
	hardAttack: number,
	defense: number,
	breakthrough: number,
	armor: number,
	piercing: number,
	hardness: number,
	maxStrength: number,
	maxOrganization: number,
	width: number,
	cost: number,
	manpower: number,
	usesFuel: boolean,
	terrainBonus: { [string]: number },
}

export type Division = {
	id: number,
	nation: number, -- nation index
	template: string,
	stats: Stats,
	location: number, -- province id
	strength: number,
	organization: number,
	path: { number }, -- provinces still to enter, next first
	progress: number, -- hours spent toward path[1]
	retreating: boolean,
	attacking: number, -- province id it attacks this hour, 0 = none
}

local Divisions = {}

Divisions.MAX_BRIGADES = 5

-- Combine brigade stats: attacks, defense, breakthrough, strength, width and cost add up; speed is the
-- slowest brigade; organization and hardness average; armor and piercing lean on the best brigade.
function Divisions.stats(template: Schema.DivisionTemplate, brigades: { [string]: Schema.BrigadeDef }): Stats
	assert(
		#template.brigades >= 1 and #template.brigades <= Divisions.MAX_BRIGADES,
		"a template has 1 to 5 brigades"
	)
	local s: Stats = {
		speed = math.huge,
		softAttack = 0,
		hardAttack = 0,
		defense = 0,
		breakthrough = 0,
		armor = 0,
		piercing = 0,
		hardness = 0,
		maxStrength = 0,
		maxOrganization = 0,
		width = 0,
		cost = 0,
		manpower = 0,
		usesFuel = false,
		terrainBonus = {},
	}
	local n = #template.brigades
	local maxArmor, maxPiercing, sumArmor, sumPiercing = 0, 0, 0, 0
	for _, id in template.brigades do
		local b = brigades[id]
		assert(b, `unknown brigade {id} in template {template.id}`)
		s.speed = math.min(s.speed, b.speed)
		s.softAttack += b.softAttack
		s.hardAttack += b.hardAttack
		s.defense += b.defense
		s.breakthrough += b.breakthrough
		s.hardness += b.hardness / n
		s.maxStrength += b.strength
		s.maxOrganization += b.organization / n
		s.width += b.width
		s.cost += b.cost
		s.manpower += b.manpower
		s.usesFuel = s.usesFuel or b.usesFuel
		maxArmor, maxPiercing = math.max(maxArmor, b.armor), math.max(maxPiercing, b.piercing)
		sumArmor += b.armor
		sumPiercing += b.piercing
		if b.terrainBonus then
			for terrain, bonus in b.terrainBonus do
				s.terrainBonus[terrain] = (s.terrainBonus[terrain] or 0) + bonus / n
			end
		end
	end
	s.armor = 0.3 * maxArmor + 0.7 * sumArmor / n
	s.piercing = 0.4 * maxPiercing + 0.6 * sumPiercing / n
	return s
end

function Divisions.new(
	id: number,
	nation: number,
	templateId: string,
	stats: Stats,
	location: number
): Division
	return {
		id = id,
		nation = nation,
		template = templateId,
		stats = stats,
		location = location,
		strength = stats.maxStrength,
		organization = stats.maxOrganization,
		path = {},
		progress = 0,
		retreating = false,
		attacking = 0,
	}
end

return Divisions
