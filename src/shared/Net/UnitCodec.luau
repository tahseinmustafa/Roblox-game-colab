--!strict
-- Packs division state into buffers for the Units RemoteEvent (issue #29,
-- docs/design/13-tech-architecture.md#networking).
--
-- Message: u8 kind (1 snapshot, 2 deltas), u32 game hour, u16 unit count, unit records,
--          u16 removed count, u16 removed ids. A snapshot replaces everything the client knows.
-- Record (16 bytes): u16 id, u8 nation, u8 template, u16 location, u16 next province (0 none),
--          u16 order target (0 none), u8 progress, u8 strength, u8 organization (each 0..255 of
--          1.0), u8 flags (1 retreating, 2 in battle, 4 attacking), u16 battle province (0 none).

export type Unit = {
	id: number,
	nation: number,
	template: number, -- index into UnitCodec.templateIds(era)
	location: number,
	nextProvince: number, -- province it is moving into, 0 = none
	target: number, -- last province of its order, 0 = none
	progress: number, -- 0..1 of the way into nextProvince
	strength: number, -- 0..1 of max
	organization: number, -- 0..1 of max
	retreating: boolean,
	inBattle: boolean,
	attacking: boolean,
	battle: number, -- province of its battle, 0 = none
}

export type Message = {
	snapshot: boolean,
	hour: number,
	units: { Unit },
	removed: { number },
}

local UnitCodec = {}

UnitCodec.KIND_SNAPSHOT = 1
UnitCodec.KIND_DELTAS = 2
UnitCodec.RECORD_BYTES = 16

local FLAG_RETREATING, FLAG_IN_BATTLE, FLAG_ATTACKING = 1, 2, 4

-- Template ids in a stable order shared by server and client.
function UnitCodec.templateIds(templates: { [string]: any }): { string }
	local ids = {}
	for id in templates do
		table.insert(ids, id)
	end
	table.sort(ids)
	return ids
end

local function toByte(fraction: number): number
	return math.clamp(math.round(fraction * 255), 0, 255)
end

-- Round fractions to what the wire carries, so the server can diff against what clients have.
function UnitCodec.quantize(unit: Unit): Unit
	local q = table.clone(unit)
	q.progress = toByte(unit.progress) / 255
	q.strength = toByte(unit.strength) / 255
	q.organization = toByte(unit.organization) / 255
	return q
end

function UnitCodec.same(a: Unit, b: Unit): boolean
	return a.id == b.id
		and a.nation == b.nation
		and a.template == b.template
		and a.location == b.location
		and a.nextProvince == b.nextProvince
		and a.target == b.target
		and toByte(a.progress) == toByte(b.progress)
		and toByte(a.strength) == toByte(b.strength)
		and toByte(a.organization) == toByte(b.organization)
		and a.retreating == b.retreating
		and a.inBattle == b.inBattle
		and a.attacking == b.attacking
		and a.battle == b.battle
end

function UnitCodec.encode(message: Message): buffer
	local units, removed = message.units, message.removed
	local b = buffer.create(7 + #units * UnitCodec.RECORD_BYTES + 2 + #removed * 2)
	buffer.writeu8(b, 0, if message.snapshot then UnitCodec.KIND_SNAPSHOT else UnitCodec.KIND_DELTAS)
	buffer.writeu32(b, 1, message.hour)
	buffer.writeu16(b, 5, #units)
	local o = 7
	for _, u in units do
		buffer.writeu16(b, o, u.id)
		buffer.writeu8(b, o + 2, u.nation)
		buffer.writeu8(b, o + 3, u.template)
		buffer.writeu16(b, o + 4, u.location)
		buffer.writeu16(b, o + 6, u.nextProvince)
		buffer.writeu16(b, o + 8, u.target)
		buffer.writeu8(b, o + 10, toByte(u.progress))
		buffer.writeu8(b, o + 11, toByte(u.strength))
		buffer.writeu8(b, o + 12, toByte(u.organization))
		local flags = (if u.retreating then FLAG_RETREATING else 0)
			+ (if u.inBattle then FLAG_IN_BATTLE else 0)
			+ (if u.attacking then FLAG_ATTACKING else 0)
		buffer.writeu8(b, o + 13, flags)
		buffer.writeu16(b, o + 14, u.battle)
		o += UnitCodec.RECORD_BYTES
	end
	buffer.writeu16(b, o, #removed)
	o += 2
	for _, id in removed do
		buffer.writeu16(b, o, id)
		o += 2
	end
	return b
end

function UnitCodec.decode(b: buffer): Message
	local kind = buffer.readu8(b, 0)
	assert(kind == UnitCodec.KIND_SNAPSHOT or kind == UnitCodec.KIND_DELTAS, "unknown unit message kind")
	local hour = buffer.readu32(b, 1)
	local count = buffer.readu16(b, 5)
	local units: { Unit } = table.create(count)
	local o = 7
	for i = 1, count do
		local flags = buffer.readu8(b, o + 13)
		units[i] = {
			id = buffer.readu16(b, o),
			nation = buffer.readu8(b, o + 2),
			template = buffer.readu8(b, o + 3),
			location = buffer.readu16(b, o + 4),
			nextProvince = buffer.readu16(b, o + 6),
			target = buffer.readu16(b, o + 8),
			progress = buffer.readu8(b, o + 10) / 255,
			strength = buffer.readu8(b, o + 11) / 255,
			organization = buffer.readu8(b, o + 12) / 255,
			retreating = bit32.btest(flags, FLAG_RETREATING),
			inBattle = bit32.btest(flags, FLAG_IN_BATTLE),
			attacking = bit32.btest(flags, FLAG_ATTACKING),
			battle = buffer.readu16(b, o + 14),
		}
		o += UnitCodec.RECORD_BYTES
	end
	local removedCount = buffer.readu16(b, o)
	o += 2
	assert(buffer.len(b) == o + removedCount * 2, "unit message has the wrong length")
	local removed = table.create(removedCount, 0)
	for i = 1, removedCount do
		removed[i] = buffer.readu16(b, o)
		o += 2
	end
	return { snapshot = kind == UnitCodec.KIND_SNAPSHOT, hour = hour, units = units, removed = removed }
end

return UnitCodec
