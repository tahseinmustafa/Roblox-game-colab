--!strict
-- Shared game constants. Tune balance and prototype settings here.

local Config = {}

Config.Version = "0.1.0"

-- Which era pack and scenario the match place loads (data/<era>/<scenario>).
Config.EraId = "ww2"
Config.ScenarioId = "test"

-- Server simulation ticks per second (docs/design/13-tech-architecture.md#simulation).
Config.TickRate = 5

Config.Map = {
	StudsPerPixel = 1, -- map pixel to world size
	Renderer = "image", -- "image" (EditableImage, prototype B) or "meshes" (per-province parts, prototype A)
	BorderWidthScale = 1, -- multiplies MapStyle border widths for the meshes renderer
}

Config.Camera = {
	MinHeight = 40,
	MaxHeight = 900,
	-- Zoom levels from docs/design/02-map-and-supply.md: strategic (far), operational, tactical (close).
	OperationalBelow = 450,
	TacticalBelow = 150,
	Tilt = 0.35, -- horizontal offset per unit of height; 0 = straight down
	PanKeysSpeed = 1.2, -- screen heights per second
}

Config.Dev = {
	-- Studio only: the server flips a random border province every few seconds, to test replication.
	RandomOwnerChanges = false,
	RandomOwnerInterval = 2,
}

return Config
