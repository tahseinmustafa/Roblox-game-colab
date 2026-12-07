--!strict
-- Land combat (issue #25, docs/design/03-land-combat.md#combat-model-simplified-hoi4).
-- One call resolves one in-game hour of one battle. Deterministic: it uses expected hits instead
-- of dice, so balance tests give stable numbers.
--
-- Each front-line division spreads its attack over the enemy front line by width. A target absorbs
-- attacks with Defense (when defending) or Breakthrough (when attacking): attacks covered by it hit
-- 10% of the time, the rest 40% (LandRules). Hits remove strength and organization.
-- Armor that beats the enemy's piercing halves damage taken and adds damage dealt.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Schema = require(ReplicatedStorage.Shared.Schema)
local Divisions = require(script.Parent.Divisions)

export type Participant = {
	division: Divisions.Division,
	river: boolean, -- attacking across a river
	strained: boolean, -- supply is strained
}

local Combat = {}

-- Fill the battle width with the most organized divisions; always at least one.
local function frontLine(side: { Participant }, width: number): { Participant }
	local active: { Participant } = {}
	for _, p in side do
		if p.division.organization > 0 and p.division.strength > 0 then
			table.insert(active, p)
		end
	end
	table.sort(active, function(a, b)
		if a.division.organization ~= b.division.organization then
			return a.division.organization > b.division.organization
		end
		return a.division.id < b.division.id
	end)
	local used, front = 0, {}
	for _, p in active do
		if #front == 0 or used + p.division.stats.width <= width then
			table.insert(front, p)
			used += p.division.stats.width
		end
	end
	return front
end
Combat.frontLine = frontLine

local function attackValue(
	rules: Schema.LandRules,
	terrain: Schema.Terrain,
	source: Participant,
	target: Divisions.Division,
	isAttacker: boolean
): number
	local d = source.division
	local s = d.stats
	local h = target.stats.hardness
	local value = (s.softAttack * (1 - h) + s.hardAttack * h) * (d.strength / s.maxStrength)
	local modifier = 1 + (s.terrainBonus[terrain] or 0)
	if isAttacker then
		local t = rules.terrain[terrain]
		modifier += t.attack + t.armorAttack * s.hardness
		if source.river then
			modifier += rules.riverAttack
		end
	end
	if source.strained then
		modifier += rules.strainedAttack
	end
	if s.armor > target.stats.piercing then
		modifier *= rules.armorDamageDealt
	end
	return value * math.max(modifier, 0.05)
end

-- Expected hits from `attacks` against a target that can absorb `absorb` of them.
local function hits(rules: Schema.LandRules, attacks: number, absorb: number): number
	return rules.hitChanceBelowDefense * math.min(attacks, absorb)
		+ rules.hitChanceAboveDefense * math.max(0, attacks - absorb)
end
Combat.hits = hits

-- Damage `sources` deal to `targets` this hour, returned per target division id.
local function volley(
	rules: Schema.LandRules,
	terrain: Schema.Terrain,
	sources: { Participant },
	targets: { Participant },
	sourcesAttack: boolean
): { [number]: { strength: number, organization: number } }
	local totalWidth = 0
	for _, t in targets do
		totalWidth += t.division.stats.width
	end
	local incoming: { [number]: number } = {}
	local weighted: { [number]: number } = {}
	for _, source in sources do
		for _, t in targets do
			local share = t.division.stats.width / totalWidth
			local a = attackValue(rules, terrain, source, t.division, sourcesAttack) * share
			local taken = if t.division.stats.armor > source.division.stats.piercing
				then rules.armorDamageTaken
				else 1
			incoming[t.division.id] = (incoming[t.division.id] or 0) + a
			weighted[t.division.id] = (weighted[t.division.id] or 0) + a * taken
		end
	end
	local damage = {}
	for _, t in targets do
		local d = t.division
		local a = incoming[d.id] or 0
		if a > 0 then
			-- Defenders absorb with Defense, attackers with Breakthrough.
			local absorb = if sourcesAttack then d.stats.defense else d.stats.breakthrough
			local h = hits(rules, a, absorb) * (weighted[d.id] / a)
			damage[d.id] = {
				strength = h * rules.strengthDamagePerHit,
				organization = h * rules.organizationDamagePerHit,
			}
		end
	end
	return damage
end

-- Resolves one hour. Mutates strength and organization. Returns the front lines that fought.
function Combat.resolveHour(
	rules: Schema.LandRules,
	terrain: Schema.Terrain,
	attackers: { Participant },
	defenders: { Participant }
): ({ Participant }, { Participant })
	local width = rules.terrain[terrain].width
	local attackFront = frontLine(attackers, width)
	local defendFront = frontLine(defenders, width)
	if #attackFront == 0 or #defendFront == 0 then
		return attackFront, defendFront
	end
	-- Both volleys use the same starting state, so neither side shoots first.
	local toDefenders = volley(rules, terrain, attackFront, defendFront, true)
	local toAttackers = volley(rules, terrain, defendFront, attackFront, false)
	local function apply(
		front: { Participant },
		damage: { [number]: { strength: number, organization: number } }
	)
		for _, p in front do
			local dmg = damage[p.division.id]
			if dmg then
				p.division.strength = math.max(0, p.division.strength - dmg.strength)
				p.division.organization = math.max(0, p.division.organization - dmg.organization)
			end
		end
	end
	apply(defendFront, toDefenders)
	apply(attackFront, toAttackers)
	return attackFront, defendFront
end

return Combat
