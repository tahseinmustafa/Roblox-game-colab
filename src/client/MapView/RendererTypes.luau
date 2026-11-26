--!strict
-- Interface both map renderers implement, so they can be swapped at runtime and compared.

export type Renderer = {
	name: string,
	-- Recolor these provinces and their borders from the current province state.
	refresh: (self: Renderer, ids: { number }) -> (),
	-- Instances the renderer created (for the performance overlay).
	instanceCount: (self: Renderer) -> number,
	destroy: (self: Renderer) -> (),
}

return {}
