--!strict
-- CircuitVerse Check: tiny validators for untrusted remote payloads. Each returns the value if valid,
-- otherwise raises a user-facing error through the caller's Net.Fail (passed in as `fail`).
local Check = {}

local function bad(what: string): never
	error({ userError = true, msg = "Invalid " .. what }, 0)
end

function Check.Table(v: any, what: string): { [any]: any }
	if typeof(v) ~= "table" then bad(what) end
	return v
end

function Check.String(v: any, what: string, maxLen: number, minLen: number?): string
	if typeof(v) ~= "string" or #v > maxLen or #v < (minLen or 0) then bad(what) end
	if not utf8.len(v) then bad(what) end
	return v
end

function Check.OptString(v: any, what: string, maxLen: number): string?
	if v == nil then return nil end
	return Check.String(v, what, maxLen)
end

function Check.Number(v: any, what: string, lo: number, hi: number): number
	if typeof(v) ~= "number" or v ~= v or v < lo or v > hi then bad(what) end
	return v
end

function Check.Int(v: any, what: string, lo: number, hi: number): number
	local n = Check.Number(v, what, lo, hi)
	if n ~= math.floor(n) then bad(what) end
	return n
end

function Check.Bool(v: any, what: string): boolean
	if typeof(v) ~= "boolean" then bad(what) end
	return v
end

function Check.Enum(v: any, what: string, allowed: { string }): string
	if typeof(v) ~= "string" or not table.find(allowed, v) then bad(what) end
	return v
end

-- Rough size guard for nested tables (counts entries, max depth).
function Check.Size(v: any, what: string, maxEntries: number, maxDepth: number?)
	local count = 0
	local function walk(x: any, depth: number)
		if depth > (maxDepth or 6) then bad(what .. " (too deep)") end
		for k, child in pairs(x) do
			count += 1
			if count > maxEntries then bad(what .. " (too large)") end
			if typeof(k) ~= "string" and typeof(k) ~= "number" then bad(what) end
			if typeof(child) == "table" then
				walk(child, depth + 1)
			elseif typeof(child) ~= "string" and typeof(child) ~= "number" and typeof(child) ~= "boolean" then
				bad(what)
			end
		end
	end
	Check.Table(v, what)
	walk(v, 1)
	return v
end

return Check
