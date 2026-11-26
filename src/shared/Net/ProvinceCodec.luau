--!strict
-- Packs province state into buffers for RemoteEvents (docs/design/13-tech-architecture.md#networking).
--
-- Snapshot: u32 tick, u16 count, then per province (1..count): u8 owner, u8 controller.
-- Deltas:   u32 tick, u16 count, then per change: u16 province id, u8 owner, u8 controller.
-- Nation indexes are 1..255, 0 = none.

export type Change = { id: number, owner: number, controller: number }

local ProvinceCodec = {}

function ProvinceCodec.encodeSnapshot(tick: number, owners: { number }, controllers: { number }): buffer
	local count = #owners
	local b = buffer.create(6 + count * 2)
	buffer.writeu32(b, 0, tick)
	buffer.writeu16(b, 4, count)
	for id = 1, count do
		local offset = 6 + (id - 1) * 2
		buffer.writeu8(b, offset, owners[id])
		buffer.writeu8(b, offset + 1, controllers[id])
	end
	return b
end

function ProvinceCodec.decodeSnapshot(b: buffer): (number, { number }, { number })
	local tick = buffer.readu32(b, 0)
	local count = buffer.readu16(b, 4)
	assert(buffer.len(b) == 6 + count * 2, "snapshot has the wrong length")
	local owners, controllers = table.create(count, 0), table.create(count, 0)
	for id = 1, count do
		local offset = 6 + (id - 1) * 2
		owners[id] = buffer.readu8(b, offset)
		controllers[id] = buffer.readu8(b, offset + 1)
	end
	return tick, owners, controllers
end

function ProvinceCodec.encodeDeltas(tick: number, changes: { Change }): buffer
	local b = buffer.create(6 + #changes * 4)
	buffer.writeu32(b, 0, tick)
	buffer.writeu16(b, 4, #changes)
	for i, change in changes do
		local offset = 6 + (i - 1) * 4
		buffer.writeu16(b, offset, change.id)
		buffer.writeu8(b, offset + 2, change.owner)
		buffer.writeu8(b, offset + 3, change.controller)
	end
	return b
end

function ProvinceCodec.decodeDeltas(b: buffer): (number, { Change })
	local tick = buffer.readu32(b, 0)
	local count = buffer.readu16(b, 4)
	assert(buffer.len(b) == 6 + count * 4, "delta batch has the wrong length")
	local changes: { Change } = table.create(count)
	for i = 1, count do
		local offset = 6 + (i - 1) * 4
		changes[i] = {
			id = buffer.readu16(b, offset),
			owner = buffer.readu8(b, offset + 2),
			controller = buffer.readu8(b, offset + 3),
		}
	end
	return tick, changes
end

return ProvinceCodec
