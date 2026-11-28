--[[
Import the free WW2 infantry rigs from the Roblox Creator Store (issue #33).

How to run: open the place in Roblox Studio, open View > Command Bar, paste this whole file
and press Enter. It needs no plugin. Safe to run again: it rebuilds the output folder.

What it does, per catalog entry:
  1. Inserts the asset with game:GetObjects (works from the Command Bar for public free models).
  2. Deletes every Script, LocalScript and ModuleScript (free models can carry hidden scripts),
     plus name tags (BillboardGui), sounds and leftover welds-to-nothing.
  3. Makes the rig a static prop: anchored, no collision, no queries, health bar off.
  4. Saves two copies under ReplicatedStorage.UnitArt.Infantry:
       Full/<key>  everything that is left (ground view, close-ups)
       Lite/<key>  body, clothing, helmet and weapon only; backpacks, webbing and other
                   accessories removed (mini soldiers in battles, many on screen)
  5. Prints a report: rig type, parts, accessories kept and removed, height in studs.

Attributes on each model: AssetId, Nation, Role, HeightStuds, RigType.
Packs with several soldiers become <key>_1, <key>_2, ...
--]]

local CATALOG = {
	-- key, asset id, nation, role
	{ "us_rifleman", 8369227094, "US", "rifleman" },
	{ "us_rifleman_b", 90161078, "US", "rifleman" },
	{ "us_mg", 9796371403, "US", "machine_gunner" },
	{ "us_marine_mg", 9772245198, "US", "machine_gunner" },
	{ "us_medic", 3023580962, "US", "medic" },
	{ "us_sergeant", 79557021, "US", "officer" },
	{ "us_pair", 12086402182, "US", "rifleman" },
	{ "uk_rifleman", 131998216246721, "UK", "rifleman" },
	{ "uk_sten", 9644006850, "UK", "smg" },
	{ "ca_rifleman", 14130813533, "CA", "rifleman" },
	{ "jp_rifleman", 11856003178, "JP", "rifleman" },
	{ "su_rifleman", 9157470161, "SU", "rifleman" },
	{ "de_rifleman", 4782056933, "DE", "rifleman" },
	{ "hu_rifleman", 2693116863, "HU", "rifleman" },
	{ "allies_rifleman", 9422379156, "ALLIES", "rifleman" },
	{ "generic_pair_a", 1530859080, "GENERIC", "rifleman" },
	{ "generic_pair_b", 1521430028, "GENERIC", "rifleman" },
	{ "mini_mesh", 4003338467, "GENERIC", "mini" }, -- single 850-triangle mesh, no rig
}

-- Accessories kept in the Lite copy: anything on the head (helmet, cap) and anything that
-- looks like a weapon. Everything else (packs, webbing, pouches, hair) goes.
local HEAD_ATTACHMENTS = { HatAttachment = true, HairAttachment = true, FaceFrontAttachment = true }
local WEAPON_WORDS = { "gun", "rifle", "weapon", "sten", "thompson", "garand", "kar", "mp40", "smg", "bar", "bren", "carbine", "m1", "mosin", "arisaka", "pistol", "bayonet" }

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local function isWeaponName(name: string): boolean
	local n = string.lower(name)
	for _, w in WEAPON_WORDS do
		if string.find(n, w, 1, true) then
			return true
		end
	end
	return false
end

local function accessoryAttachmentName(acc: Accessory): string?
	local handle = acc:FindFirstChild("Handle")
	if handle then
		for _, child in handle:GetChildren() do
			if child:IsA("Attachment") then
				return child.Name
			end
		end
	end
	return nil
end

local function strip(root: Instance): number
	local removed = 0
	for _, d in root:GetDescendants() do
		if d:IsA("LuaSourceContainer") or d:IsA("BillboardGui") or d:IsA("Sound") then
			d:Destroy()
			removed += 1
		end
	end
	return removed
end

local function makeStatic(model: Model)
	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") then
			d.Anchored = true
			d.CanCollide = false
			d.CanQuery = false
			d.CanTouch = false
		elseif d:IsA("Humanoid") then
			d.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
			d.HealthDisplayType = Enum.HumanoidHealthDisplayType.AlwaysOff
			d.NameDisplayDistance = 0
		end
	end
	local hrp = model:FindFirstChild("HumanoidRootPart")
	if hrp and hrp:IsA("BasePart") then
		model.PrimaryPart = hrp
		hrp.Transparency = 1
	end
end

local function makeLite(model: Model): (number, number)
	local kept, removed = 0, 0
	for _, d in model:GetDescendants() do
		if d:IsA("Accessory") then
			local att = accessoryAttachmentName(d)
			if (att and HEAD_ATTACHMENTS[att]) or isWeaponName(d.Name) then
				kept += 1
			else
				d:Destroy()
				removed += 1
			end
		end
	end
	return kept, removed
end

local function countParts(model: Instance): number
	local n = 0
	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") then
			n += 1
		end
	end
	return n
end

local function rigType(model: Model): string
	local hum = model:FindFirstChildWhichIsA("Humanoid")
	if not hum then
		return "none"
	end
	return hum.RigType == Enum.HumanoidRigType.R15 and "R15" or "R6"
end

-- Split an inserted asset into soldier models (one per Humanoid, or the whole thing if none).
local function soldiersIn(objects: { Instance }): { Model }
	local found: { Model } = {}
	for _, obj in objects do
		for _, d in obj:GetDescendants() do
			if d:IsA("Humanoid") and d.Parent and d.Parent:IsA("Model") then
				table.insert(found, d.Parent :: Model)
			end
		end
	end
	if #found == 0 then
		local m = Instance.new("Model")
		for _, obj in objects do
			obj.Parent = m
		end
		table.insert(found, m)
	end
	return found
end

-- Output folders (rebuilt every run).
local art = ReplicatedStorage:FindFirstChild("UnitArt") or Instance.new("Folder")
art.Name = "UnitArt"
art.Parent = ReplicatedStorage
local old = art:FindFirstChild("Infantry")
if old then
	old:Destroy()
end
local infantry = Instance.new("Folder")
infantry.Name = "Infantry"
infantry.Parent = art
local fullFolder = Instance.new("Folder")
fullFolder.Name = "Full"
fullFolder.Parent = infantry
local liteFolder = Instance.new("Folder")
liteFolder.Name = "Lite"
liteFolder.Parent = infantry

print("UnitArt infantry import: " .. #CATALOG .. " assets")
local okCount, failCount = 0, 0
for _, entry in CATALOG do
	local key, id, nation, role = entry[1], entry[2], entry[3], entry[4]
	local ok, objects = pcall(function()
		return game:GetObjects("rbxassetid://" .. tostring(id))
	end)
	if not ok or not objects or #objects == 0 then
		warn(string.format("  %-16s %d  FAILED: %s", key, id, tostring(objects)))
		failCount += 1
		continue
	end
	local scriptsRemoved = 0
	for _, obj in objects do
		scriptsRemoved += strip(obj)
	end
	local soldiers = soldiersIn(objects)
	for i, soldier in soldiers do
		local name = #soldiers > 1 and (key .. "_" .. i) or key
		soldier.Name = name
		makeStatic(soldier)
		local size = soldier:GetExtentsSize()
		local attrs = {
			AssetId = id,
			Nation = nation,
			Role = role,
			HeightStuds = math.floor(size.Y * 100 + 0.5) / 100,
			RigType = rigType(soldier),
		}
		for k, v in attrs do
			soldier:SetAttribute(k, v)
		end
		soldier.Parent = fullFolder
		local lite = soldier:Clone()
		local kept, removed = makeLite(lite)
		lite.Parent = liteFolder
		print(string.format(
			"  %-16s %-15d %-4s parts full %3d lite %3d | accessories kept %d removed %d | scripts removed %d | %.1f studs tall",
			name, id, attrs.RigType, countParts(soldier), countParts(lite), kept, removed, scriptsRemoved, size.Y
		))
		okCount += 1
	end
end
print(string.format("Done: %d soldier models in ReplicatedStorage.UnitArt.Infantry (Full + Lite), %d assets failed", okCount, failCount))
