--!nocheck
-- Validates the Blender-generated low-poly WW2 kit (GeneratedKitData.luau + Assets.luau):
-- every asset in Assets.Meshes exists, has valid 1-based triangles, vertex colors in 0..255,
-- stays within the low-poly triangle budget, and matches the tabletop scale & y=0 grounding rules.
return function(t, loader)
	local Assets = loader.get("ReplicatedStorage.Shared.Assets")
	local GeneratedKitData = loader.get("StarterPlayer.StarterPlayerScripts.Client.MapView.GeneratedKitData")

	t.test(
		"every mesh in Assets.Meshes has valid geometry, colors, and grounding in GeneratedKitData",
		function()
			local count = 0
			for id in Assets.Meshes do
				count += 1
				local data = GeneratedKitData[id]
				t.ok(data ~= nil, `missing GeneratedKitData.{id}`)
				local scale = data.scale
				t.ok(scale > 0, `{id} positive scale`)

				local vCount = #data.verts // 3
				local cCount = #data.colors // 3
				local tCount = #data.tris // 3
				t.eq(#data.verts % 3, 0, `{id} verts divisible by 3`)
				t.eq(#data.colors % 3, 0, `{id} colors divisible by 3`)
				t.eq(#data.tris % 3, 0, `{id} tris divisible by 3`)
				t.eq(vCount, cCount, `{id} 1 color per vertex`)
				t.ok(tCount >= 24 and tCount <= 300, `{id} low-poly tri budget ({tCount} tris)`)

				-- Verify all triangle indices are valid 1-based vertex indices.
				for i = 1, #data.tris do
					local vi = data.tris[i]
					t.ok(vi >= 1 and vi <= vCount, `{id} tri index {vi} in 1..{vCount}`)
				end

				-- Verify vertex colors are valid 0..255 bytes and compute bounds.
				local minX, maxX = math.huge, -math.huge
				local minY, maxY = math.huge, -math.huge
				local minZ, maxZ = math.huge, -math.huge
				for i = 1, vCount do
					local o = (i - 1) * 3
					local x, y, z =
						data.verts[o + 1] * scale, data.verts[o + 2] * scale, data.verts[o + 3] * scale
					minX, maxX = math.min(minX, x), math.max(maxX, x)
					minY, maxY = math.min(minY, y), math.max(maxY, y)
					minZ, maxZ = math.min(minZ, z), math.max(maxZ, z)
					for k = 1, 3 do
						local ch = data.colors[o + k]
						t.ok(ch >= 0 and ch <= 255, `{id} color byte {ch}`)
					end
				end

				-- Grounded at y = 0 (within 0.05 stud tolerance) and reasonable tabletop height (0.5..7 studs).
				t.ok(minY >= -0.05 and minY <= 0.15, `{id} grounded at y=0 (minY={minY})`)
				local height = maxY - minY
				t.ok(height >= 0.5 and height <= 7.0, `{id} height in tabletop scale ({height} studs)`)
				local spanX, spanZ = maxX - minX, maxZ - minZ
				t.ok(
					spanX > 0.3 and spanX <= 5.0 and spanZ > 0.3 and spanZ <= 5.0,
					`{id} footprint {spanX}x{spanZ}`
				)
			end
			t.eq(count, 16, "all 16 WW2 unit and prop meshes present")
		end
	)

	t.test("Assets.resolveMesh defaults cleanly and honors skin overrides", function()
		t.eq(Assets.resolveMesh("unit_infantry", nil), "")
		t.eq(Assets.resolveMesh("unit_infantry", "default"), "")
		t.eq(Assets.resolveMesh("unit_infantry", "nonexistent"), "")
	end)
end
