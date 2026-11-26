--!nocheck
-- Unit tests for pure Luau modules, run outside Studio with Lune:  lune run tests/run.luau
-- Each file in tests/specs/ returns function(t, loader). Exit code 1 on any failure.

local fs = require("@lune/fs")
local process = require("@lune/process")

local Loader = require("./loader")

local passed, failed = 0, 0
local failures = {}

local function deepEqual(a, b): boolean
	if type(a) ~= type(b) then
		return false
	end
	if type(a) ~= "table" then
		return a == b
	end
	for k, v in a do
		if not deepEqual(v, b[k]) then
			return false
		end
	end
	for k in b do
		if a[k] == nil then
			return false
		end
	end
	return true
end

local function makeT(specName: string)
	local t = {}
	function t.test(name: string, fn: () -> ())
		local ok, err = pcall(fn)
		if ok then
			passed += 1
		else
			failed += 1
			table.insert(failures, `{specName} > {name}\n    {err}`)
		end
	end
	function t.eq(actual, expected, message: string?)
		if not deepEqual(actual, expected) then
			error(`{message or "values differ"}: expected {tostring(expected)}, got {tostring(actual)}`, 2)
		end
	end
	function t.ok(value, message: string?)
		if not value then
			error(message or "expected a truthy value", 2)
		end
	end
	return t
end

local specs = fs.readDir("tests/specs")
table.sort(specs)
for _, file in specs do
	if string.sub(file, -5) == ".luau" then
		local spec = require(`./specs/{string.sub(file, 1, -6)}`)
		-- A fresh loader per spec, so module state does not leak between specs.
		spec(makeT(file), Loader.new())
	end
end

for _, failure in failures do
	print(`FAIL {failure}`)
end
print(`{passed} passed, {failed} failed`)
process.exit(if failed > 0 then 1 else 0)
