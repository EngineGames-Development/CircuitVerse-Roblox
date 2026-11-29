--!strict
-- CircuitVerse VirtualFS: the in-memory filesystem of the simulated Volta Pi. It is game data only:
-- it never touches real files. Limits keep saves small: 40 files, 4 KB per file, 48 KB total.
local FS = {}
FS.__index = FS

local MAX_FILES = 40
local MAX_FILE = 4096
local MAX_TOTAL = 48 * 1024

export type Node = { kind: string, children: { [string]: Node }?, data: string? }

function FS.new()
	local self = setmetatable({}, FS)
	self.root = { kind = "dir", children = {} } :: Node
	self.cwd = "/home/volta"
	self:Mkdir("/home")
	self:Mkdir("/home/volta")
	self:Mkdir("/etc")
	self:Write("/etc/hostname", "volta-pi", false)
	self:Write("/home/volta/README.txt", "Welcome to the Volta Pi!\nType 'help' for commands. Try: python blink.py\n", false)
	self:Write(
		"/home/volta/blink.py",
		'import gpio, time\n\ngpio.setup(17, gpio.OUT)\nfor i in range(10):\n    gpio.output(17, 1)\n    time.sleep(0.5)\n    gpio.output(17, 0)\n    time.sleep(0.5)\nprint("done")\n',
		false
	)
	return self
end

function FS:Normalize(path: string): string
	if path == "" then return self.cwd end
	if string.sub(path, 1, 1) == "~" then path = "/home/volta" .. string.sub(path, 2) end
	if string.sub(path, 1, 1) ~= "/" then path = self.cwd .. "/" .. path end
	local parts = {}
	for part in string.gmatch(path, "[^/]+") do
		if part == ".." then
			table.remove(parts)
		elseif part ~= "." then
			table.insert(parts, part)
		end
	end
	return "/" .. table.concat(parts, "/")
end

function FS:Resolve(path: string): (Node?, string)
	local full = self:Normalize(path)
	local node = self.root
	for part in string.gmatch(full, "[^/]+") do
		if node.kind ~= "dir" then return nil, full end
		local nxt = (node.children :: any)[part]
		if not nxt then return nil, full end
		node = nxt
	end
	return node, full
end

local function parentAndName(full: string): (string, string)
	local parent, name = string.match(full, "^(.*)/([^/]+)$")
	return (parent == "" and "/" or parent) :: string, name :: string
end

function FS:Stats(): (number, number)
	local files, bytes = 0, 0
	local function walk(n: Node)
		if n.kind == "file" then
			files += 1
			bytes += #(n.data or "")
		else
			for _, c in pairs(n.children :: any) do
				walk(c)
			end
		end
	end
	walk(self.root)
	return files, bytes
end

local function validName(name: string): boolean
	return #name > 0 and #name <= 32 and string.match(name, "^[%w%._%-]+$") ~= nil
end

function FS:Mkdir(path: string): (boolean, string?)
	local full = self:Normalize(path)
	if full == "/" then return false, "File exists" end
	local parentPath, name = parentAndName(full)
	local parent = self:Resolve(parentPath)
	if not parent or parent.kind ~= "dir" then return false, "No such directory: " .. parentPath end
	if not validName(name) then return false, "Invalid name" end
	if (parent.children :: any)[name] then return false, "File exists" end
	local files = self:Stats()
	if files >= MAX_FILES then return false, "Filesystem full (" .. MAX_FILES .. " entries max)" end
	local siblings = parent.children :: any
	siblings[name] = { kind = "dir", children = {} }
	return true, nil
end

function FS:Write(path: string, text: string, append: boolean): (boolean, string?)
	local full = self:Normalize(path)
	local parentPath, name = parentAndName(full)
	local parent = self:Resolve(parentPath)
	if not parent or parent.kind ~= "dir" then return false, "No such directory: " .. parentPath end
	if not validName(name) then return false, "Invalid file name" end
	local node = (parent.children :: any)[name]
	if node and node.kind == "dir" then return false, "Is a directory" end
	local newData = (append and node and node.data or "") .. text
	if #newData > MAX_FILE then return false, "File too large (max " .. MAX_FILE .. " bytes)" end
	local files, bytes = self:Stats()
	if not node and files >= MAX_FILES then return false, "Filesystem full" end
	if bytes - (node and #(node.data or "") or 0) + #newData > MAX_TOTAL then return false, "No space left on device" end
	if node then
		node.data = newData
	else
		local siblings = parent.children :: any
		siblings[name] = { kind = "file", data = newData }
	end
	return true, nil
end

function FS:Read(path: string): (boolean, string)
	local node, full = self:Resolve(path)
	if not node then return false, full end
	if node.kind ~= "file" then return false, full .. " is a directory" end
	return true, node.data or ""
end

function FS:Exists(path: string): boolean
	return (self:Resolve(path)) ~= nil
end

function FS:List(path: string): (boolean, any)
	local node, full = self:Resolve(path)
	if not node then return false, full end
	if node.kind ~= "dir" then return true, { (string.match(full, "[^/]+$")) } end
	local names = {}
	for name, c in pairs(node.children :: any) do
		table.insert(names, c.kind == "dir" and (name .. "/") or name)
	end
	table.sort(names)
	return true, names
end

function FS:Remove(path: string): (boolean, string?)
	local full = self:Normalize(path)
	if full == "/" or full == "/home" or full == "/home/volta" then return false, "Permission denied" end
	local parentPath, name = parentAndName(full)
	local parent = self:Resolve(parentPath)
	if not parent or not (parent.children :: any)[name] then return false, "No such file" end
	local node = (parent.children :: any)[name]
	if node.kind == "dir" and next(node.children) then return false, "Directory not empty" end
	local siblings = parent.children :: any
	siblings[name] = nil
	return true, nil
end

function FS:Cd(path: string): (boolean, string?)
	local node, full = self:Resolve(path)
	if not node then return false, "No such directory: " .. full end
	if node.kind ~= "dir" then return false, "Not a directory: " .. full end
	self.cwd = full
	return true, nil
end

-- Flat, validated serialization for project saves.
function FS:Serialize()
	local out = {}
	local function walk(n: Node, path: string)
		if n.kind == "file" then
			table.insert(out, { path, n.data })
		else
			if path ~= "" then table.insert(out, { path .. "/" }) end
			for name, c in pairs(n.children :: any) do
				walk(c, path .. "/" .. name)
			end
		end
	end
	walk(self.root, "")
	return out
end

function FS.Deserialize(data: any)
	local fs = FS.new()
	if typeof(data) ~= "table" then return fs end
	fs.root = { kind = "dir", children = {} }
	local count = 0
	for _, entry in ipairs(data) do
		count += 1
		if count > MAX_FILES + 4 then break end
		if typeof(entry) == "table" and typeof(entry[1]) == "string" and #entry[1] < 200 then
			local p = entry[1]
			if string.sub(p, -1) == "/" then
				fs:Mkdir(string.sub(p, 1, -2))
			elseif typeof(entry[2]) == "string" then
				fs:Write(p, string.sub(entry[2], 1, MAX_FILE), false)
			end
		end
	end
	if not fs:Exists("/home/volta") then
		fs:Mkdir("/home")
		fs:Mkdir("/home/volta")
	end
	fs.cwd = "/home/volta"
	return fs
end

return FS
