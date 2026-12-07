--!strict
-- Shared game constants. Tune balance and prototype settings here.

local Config = {}

Config.Version = "0.1.0"

-- Which era pack and scenario the match place loads (data/<era>/<scenario>).
Config.EraId = "ww2"
Config.ScenarioId = "world"

-- Server simulation ticks per second (docs/design/13-tech-architecture.md#simulation).
Config.TickRate = 5

-- Game clock: about 3 real seconds per in-game day at normal speed, so 1939 to 1945 takes about
-- 2 hours (docs/design/01-overview-and-eras.md#core-loop). The land simulation steps in hours.
Config.Clock = {
	HoursPerSecond = 8,
	SpeedOptions = { 0.5, 1, 2, 3 }, -- Studio test tool only; live matches run at Config.Match.Speed
}

Config.Map = {
	-- Map pixel to world size. The world map is drawn at 4 studs per pixel so a European province
	-- is about 60 studs across, like the test map, and walking avatars and unit miniatures keep the
	-- same scale (docs/design/19-ground-view.md). Read it with Config.studsPerPixel().
	StudsPerPixel = 1,
	ScenarioStudsPerPixel = { world = 4 } :: { [string]: number },
	-- "image" (one EditableImage, prototype B), "meshes" (per-province parts, prototype A) or "tiles"
	-- (tiled images streamed near the camera). Maps over 1024 pixels always use "tiles".
	Renderer = "image",
	BorderWidthScale = 1, -- multiplies MapStyle border widths for the meshes renderer
	-- How map images sit on their parts: "decal" (drawn at every graphics quality, but lit: sun
	-- glare), "surfacegui" (unlit, not drawn at quality 1 and 2) or "both" (the unlit SurfaceGui
	-- over the decal where it is drawn). Playtest #32 rounds 4-5; src/client/MapView/MapSurface.luau.
	TileSurface = "both",
	-- Turns decal images to match the SurfaceGui/flat map: 90 (playtest #32 round 5, H18).
	DecalRotation = 90,
	-- Decals are lit; under our matte war-room lighting (EnvironmentSpecularScale = 0) keep
	-- them near full brightness so 3D tiles match the strategic FlatOverlay without dark seams.
	DecalTint = 0.94,
	-- HOI4 close-up visual overhaul (docs/design/20-hoi4-map-and-models.md):
	DetailSubpixels = 4, -- 4x spatial supersampling (124 map px -> 512x512 = 1.0 stud/px, 1 MB each)
	Relief3D = true, -- 32x32 EditableMesh 3D topographic terrain on detail tiles below FlatAbove
	MaxReliefHeight = 30, -- peak Alpine/Himalayan elevation in studs (20 looked flat next to HoI4)
	-- Tiling grass-fleck texture over close-up tiles (src/client/MapView/GroundDetail.luau).
	GroundDetail = true,
	GroundDetailStuds = 32, -- studs per repeat of the 256 x 256 detail image
	DefaultTheme = "default", -- "default" | "parchment_brass" | "night_ops"
	-- Matte war-room lighting. The map images already carry their own hillshade, so ambient light is
	-- kept low enough that the 3D map is not washed out (user, 2026-12-03: "pale, pastel"), and the
	-- sun comes from the north-west like the baked shading: a southern-hemisphere latitude puts the
	-- Roblox sun in the north (-Z, north on our map), and the afternoon puts it in the west.
	Lighting = {
		EnvironmentSpecularScale = 0,
		EnvironmentDiffuseScale = 0.25,
		ClockTime = 15.5,
		GeographicLatitude = -35,
		Brightness = 1.7,
		Ambient = { 112, 110, 108 },
		OutdoorAmbient = { 118, 116, 112 },
		ShadowSoftness = 0.35,
		-- Distance haze for the tilted 3D view only (the flat strategic map is screen GUI, which
		-- Atmosphere does not touch; round 4 turned the whole map grey when the 3D map was seen
		-- from thousands of studs up).
		AtmosphereDensity = 0.32,
		AtmosphereHaze = 1.4,
		AtmosphereColor = { 172, 182, 196 },
		AtmosphereDecay = { 92, 108, 128 },
		-- Grade: more contrast, less saturation and a cool tint, like HoI4's dark, moody close zoom.
		Contrast = 0.14,
		Saturation = -0.12,
		Tint = { 232, 238, 250 },
	},
}

function Config.studsPerPixel(): number
	return Config.Map.ScenarioStudsPerPixel[Config.ScenarioId] or Config.Map.StudsPerPixel
end

Config.Camera = {
	MinHeight = 40,
	MaxHeight = 900,
	-- Zoom levels from docs/design/02-map-and-supply.md: strategic (far), operational, tactical (close).
	OperationalBelow = 450,
	TacticalBelow = 150,
	Tilt = 0.35, -- horizontal offset per unit of height; 0 = straight down
	-- Higher up the camera looks straight down and the map is drawn flat on screen (FlatOverlay):
	-- at graphics quality 1 and 2 parts farther than about 400-500 studs are not drawn (playtest
	-- #32 round 5), and Automatic picks those levels. Studs, not scaled by studs per pixel: the
	-- limit is a distance. Flat from FlatAbove; the tilt eases in down to FlatAbove * TiltFull.
	-- At FlatAbove the screen corners are about 1.75 x FlatAbove away, so keep it near 260.
	FlatAbove = 260,
	TiltFull = 0.7,
	PanKeysSpeed = 1.2, -- screen heights per second
}

Config.Match = {
	ProvincesPerDivision = 2, -- starting army size: one division per this many land provinces
	AIThinkHours = 6, -- the AI re-plans for unseated nations every this many in-game hours
	ArmyThinkHours = 2, -- armies with front and arrow orders re-plan this often
	OrderInterval = 0.15, -- seconds between order intents a player may send
	-- Wars declared at match start, by nation tag, until diplomacy exists (test map tags).
	StartWars = { { "RED", "BLU" }, { "GRN", "YEL" } },
	Speed = 1, -- game speed multiplier, one of Config.Clock.SpeedOptions; fixed for the whole match
	-- Each player picks their nation on a picker when they join; the AI plays every nation nobody
	-- picked (issue #22). false = players are seated automatically by the scenario's seatOrder
	-- (handy for quick dev tests).
	PickNation = true,
}

-- Ground view (docs/design/19-ground-view.md): players walk on the map as avatars, see units as
-- miniatures and zoom out to the strategic map camera.
-- Living map props (src/client/MapView/MapProps.luau): towns and tree clumps near the camera while
-- the 3D map shows. Studs at avatar scale.
Config.Props = {
	Enabled = true,
	Radius = 380, -- studs around where the camera looks (towns, woods, vehicles); woods are dense, so not 520
	TownBase = 4, -- buildings in a town with no victory points; +2 per victory point, +6 if urban
	TownSpread = 2.2, -- town radius = this * sqrt(buildings)
	-- Woods (MapForest density, every green province): a tree candidate every TreeSpacing studs,
	-- kept with the local forest density as probability; at most TreesPerProvince per province.
	TreeSpacing = 5.5,
	TreesPerProvince = 160,
	-- Rail and road network (MapLinks), in province hops.
	RailLinksPerTown = 3,
	RailMaxHops = 9,
	RoadLinksPerTown = 2,
	RoadMaxHops = 4,
	TrainChance = 0.2, -- share of rail links with a train running on them
	TruckChance = 0.2,
	TrainSpeed = 9, -- studs per second
	TruckSpeed = 6,
}

Config.Ground = {
	Enabled = true, -- show the Walk button
	-- After picking a nation the player starts as an avatar standing at its capital; scrolling out
	-- (or V) switches to the map view. false = the match starts in the map view.
	StartWalking = true,
	MaxZoom = 90, -- studs; scrolling out past this switches to the map camera
	MinZoom = 6,
	WalkSpeed = 24, -- studs per second (Roblox default is 16); about 5 s across a test-map province
	ModelRadius = 260, -- unit miniatures are built within this many studs of the camera focus
	CounterLift = 9, -- studs above the ground for counters while walking, so they float over models
}

Config.Counters = {
	-- Default unit counter style (src/client/MapView/CounterStyles.luau). Players switch with the
	-- "Symbols" button; "nato" and "simple" are free, paid regional styles come later.
	DefaultStyle = "nato",
}

-- Developer test tools. All OFF by default so a normal playtest is a normal match: fixed game
-- speed, no debug buttons, nothing scripted. Set Enabled = true (Studio only; live servers never
-- honour any of these) to get the tools below.
Config.Dev = {
	Enabled = false,
	-- Pause and Speed buttons. Live PvP matches never allow them.
	ClockControls = true,
	-- "Renderer" button and F2 (switch map renderer), "Dev: next owner" button and G.
	DebugButtons = true,
	-- Studio only: the server flips a random border province every few seconds, to test replication.
	RandomOwnerChanges = false,
	RandomOwnerInterval = 2,
}

return Config
