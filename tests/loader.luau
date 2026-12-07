--!nocheck
-- Loads this project's ModuleScripts outside Roblox, in Lune, by emulating the Rojo tree from
-- default.project.json. `script`, `script.Parent.X`, `require(instance)` and
-- `game:GetService(name)` resolve to files, so pure modules run unchanged in tests.
-- Modules that touch real engine APIs (Instance.new, RemoteEvents, rendering) are not testable here.

local fs = require("@lune/fs")
local luau = require("@lune/luau")
local serde = require("@lune/serde")

local Loader = {}

type Node = {
	name: string,
	parent: Node?,
	children: { [string]: Node },
	file: string?, -- module source file, if this node is a ModuleScript or Script
}

local function newNode(name: string, parent: Node?): Node
	local node = { name = name, parent = parent, children = {}, file = nil }
	if parent then
		parent.children[name] = node
	end
	return node
end

local function stripExtension(name: string): string?
	for _, suffix in { ".server.luau", ".client.luau", ".luau", ".server.lua", ".client.lua", ".lua" } do
		if string.sub(name, -#suffix) == suffix then
			return string.sub(name, 1, -#suffix - 1)
		end
	end
	return nil
end

local function mountPath(node: Node, path: string)
	if fs.isFile(path) then
		node.file = path
		return
	end
	if not fs.isDir(path) then
		return
	end
	for _, entry in fs.readDir(path) do
		local full = path .. "/" .. entry
		if fs.isDir(full) then
			mountPath(newNode(entry, node), full)
		else
			local base = stripExtension(entry)
			if base == "init" then
				node.file = full
			elseif base then
				newNode(base, node).file = full
			end
		end
	end
end

local function mountTree(node: Node, tree: { [string]: any })
	local path = tree["$path"]
	if type(path) == "table" then
		path = path.optional
	end
	if type(path) == "string" then
		mountPath(node, path)
	end
	for key, value in tree do
		if string.sub(key, 1, 1) ~= "$" and type(value) == "table" then
			mountTree(newNode(key, node), value)
		end
	end
end

function Loader.new(projectFile: string?)
	local project = serde.decode("json", fs.readFile(projectFile or "default.project.json"))
	local root = newNode("game", nil)
	mountTree(root, project.tree)

	local proxies: { [Node]: any } = {}
	local cache: { [Node]: any } = {}
	local proxyToNode: { [any]: Node } = {}
	local requireModule

	local function proxyFor(node: Node)
		if proxies[node] then
			return proxies[node]
		end
		local proxy = setmetatable({}, {
			__index = function(_, key)
				if key == "Name" then
					return node.name
				elseif key == "Parent" then
					return node.parent and proxyFor(node.parent)
				elseif key == "WaitForChild" or key == "FindFirstChild" then
					return function(_, name)
						local child = node.children[name]
						return child and proxyFor(child)
					end
				elseif key == "GetService" then
					return function(_, name)
						local child = root.children[name]
						assert(child, `test loader: service {name} is not in the project tree`)
						return proxyFor(child)
					end
				end
				local child = node.children[key]
				if not child then
					error(`test loader: {key} is not a child of {node.name}`, 2)
				end
				return proxyFor(child)
			end,
			__tostring = function()
				return node.name
			end,
		})
		proxies[node] = proxy
		proxyToNode[proxy] = node
		return proxy
	end

	local game = proxyFor(root)

	function requireModule(target)
		local node = proxyToNode[target]
		assert(node and node.file, `test loader: cannot require {tostring(target)}`)
		if cache[node] ~= nil then
			return cache[node]
		end
		local source = fs.readFile(node.file)
		local chunk = luau.load(source, {
			debugName = node.file,
			environment = {
				script = target,
				game = game,
				require = requireModule,
			},
		})
		local result = chunk()
		cache[node] = result
		return result
	end

	return {
		game = game,
		require = requireModule,
		-- Convenience: require by path from the DataModel, e.g. "ReplicatedStorage.Shared.Signal".
		get = function(path: string)
			local current = game
			for part in string.gmatch(path, "[^%.]+") do
				current = current[part]
			end
			return requireModule(current)
		end,
	}
end

return Loader
