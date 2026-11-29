-- CircuitVerse minimal test runner. Each spec module returns { ["test name"] = function(t) ... end }.
-- Run in Studio: require(game.ServerStorage.CircuitVerseTests.TestRunner).RunAll()
local Runner = {}

local function makeT(failures, name)
	local t = {}
	function t.ok(cond, msg)
		if not cond then
			table.insert(failures, name .. ": " .. (msg or "assertion failed"))
			error("__fail", 0)
		end
	end
	function t.eq(a, b, msg)
		if a ~= b then
			table.insert(failures, name .. ": " .. (msg or "") .. " expected " .. tostring(b) .. ", got " .. tostring(a))
			error("__fail", 0)
		end
	end
	function t.near(a, b, tol, msg)
		if typeof(a) ~= "number" or math.abs(a - b) > tol then
			table.insert(failures, name .. ": " .. (msg or "") .. string.format(" expected %.4g ± %.3g, got %s", b, tol, tostring(a)))
			error("__fail", 0)
		end
	end
	return t
end

-- Studio caches require() results per session, so every run loads a fresh clone of the
-- source tree; specs are written as function(OW) return { tests } end.
local function freshRoot()
	return game:GetService("ReplicatedStorage").CircuitVerse:Clone()
end

function Runner.RunModule(mod: ModuleScript, root)
	local specs = require(mod:Clone())(root or freshRoot())
	local passed, failures = 0, {}
	local names = {}
	for name in pairs(specs) do
		table.insert(names, name)
	end
	table.sort(names)
	for _, name in ipairs(names) do
		local before = #failures
		local ok, err = pcall(specs[name], makeT(failures, mod.Name .. " › " .. name))
		if not ok and err ~= "__fail" then table.insert(failures, mod.Name .. " › " .. name .. ": error " .. tostring(err)) end
		if #failures == before then
			passed += 1
		end
	end
	return passed, failures
end

function Runner.RunAll()
	local total, allFailures = 0, {}
	local root = freshRoot()
	for _, m in ipairs(script.Parent:GetChildren()) do
		if m:IsA("ModuleScript") and m.Name ~= "TestRunner" then
			local p, f = Runner.RunModule(m, root)
			total += p
			for _, x in ipairs(f) do
				table.insert(allFailures, x)
			end
		end
	end
	local lines = { string.format("%d passed, %d failed", total, #allFailures) }
	for _, f in ipairs(allFailures) do
		table.insert(lines, "  ✗ " .. f)
	end
	return table.concat(lines, "\n")
end

return Runner
