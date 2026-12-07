--!strict
-- Interface both map renderers implement, so they can be swapped at runtime and compared.

export type Renderer = {
	name: string,
	-- Recolor these provinces and their borders from the current province state.
	refresh: (self: Renderer, ids: { number }) -> (),
	-- Instances the renderer created (for the performance overlay).
	instanceCount: (self: Renderer) -> number,
	destroy: (self: Renderer) -> (),
	-- False if the renderer's instances were removed by something else (playtest #32: the map
	-- surface sometimes vanished in multi-window Studio tests). Returns a reason for the log.
	alive: (self: Renderer) -> (boolean, string?),
	-- Optional: draw the map flat on screen while the camera looks straight down (strategic
	-- zoom), so it shows where far parts are not drawn at low graphics quality (playtest #32, H4).
	setFlat: ((self: Renderer, on: boolean) -> ())?,
}

return {}
