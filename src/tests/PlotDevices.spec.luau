-- World parts on a personal bench: the plot missions and the server-side device evaluation.
return function(OW)
	local Model = require(OW.Simulation.CircuitModel)
	local Registry = require(OW.Shared.ComponentRegistry)
	local Checks = require(OW.Content.MissionChecks)
	local Missions = require(OW.Content.Missions)
	local PlotDevices = require(game:GetService("ServerScriptService").CircuitVerseServer.Services.PlotDeviceService:Clone())

	local function run(id, circuit)
		local ok, results = Checks.Run(Missions.ById[id], { circuit = Model.Serialize(circuit) })
		local msgs = {}
		for _, r in ipairs(results) do
			table.insert(msgs, (r.ok and "ok: " or "FAIL: ") .. r.text)
		end
		return ok, table.concat(msgs, " | ")
	end

	local function rails(c)
		Model.AddWire(c, "PSU:+", "1,1", 1)
		Model.AddWire(c, "PSU:-", "1,0", 2)
	end

	-- lamp post straight across the rails: + leg in column 5, − leg in column 7
	local function lampCircuit(connectGround)
		local c = Model.New()
		rails(c)
		Model.AddWire(c, "2,1", "5,2", 1)
		Model.AddComponent(c, "world_lamp", 5, 3, 0)
		if connectGround then Model.AddWire(c, "7,2", "3,0", 2) end
		return c
	end

	-- gate opener behind a push button (same button layout as the Push-to-Light mission)
	local function gateCircuit(withButton)
		local c = Model.New()
		rails(c)
		if withButton then
			Model.AddComponent(c, "button", 3, 6, 0) -- A side column 3, B side column 5
			Model.AddWire(c, "3,2", "2,1", 1)
		else
			Model.AddWire(c, "2,1", "5,2", 1)
		end
		Model.AddComponent(c, "world_gate", 5, 3, 0)
		Model.AddWire(c, "7,2", "4,0", 2)
		return c
	end

	local function rec(circuit)
		return { bench = { circuit = circuit, version = 1 }, version = -1 }
	end

	return {
		["world parts are tier 0 loads in the plot category"] = function(t)
			for _, id in ipairs({ "world_lamp", "world_fan", "world_gate" }) do
				local def = Registry.Get(id)
				t.ok(def ~= nil, id .. " exists")
				t.eq(def.sim, "load", id .. " sim")
				t.eq(def.tier, 0, id .. " tier")
				t.eq(def.category, "world", id .. " category")
				t.ok(def.world == true, id .. " drives the world")
			end
		end,
		["Light Up Your Plot accepts a powered lamp, rejects an open one"] = function(t)
			local ok, msg = run("t0_plot_lamp", lampCircuit(true))
			t.ok(ok, msg)
			local bad = run("t0_plot_lamp", lampCircuit(false))
			t.ok(not bad, "lamp with an open − leg must not pass")
		end,
		["Doorbell Gate needs the button to control the gate"] = function(t)
			local ok, msg = run("t0_plot_gate", gateCircuit(true))
			t.ok(ok, msg)
			local always = run("t0_plot_gate", gateCircuit(false))
			t.ok(not always, "a gate wired straight to power ignores no button and must not pass")
		end,
		["server evaluation drives lamp, fan and gate"] = function(t)
			local lamp = PlotDevices.Evaluate(rec(lampCircuit(true)))
			t.ok(lamp > 0.5, "lamp level " .. tostring(lamp))
			local off = PlotDevices.Evaluate(rec(lampCircuit(false)))
			t.eq(off, 0, "open lamp is dark")
			local c = Model.New()
			rails(c)
			Model.AddWire(c, "2,1", "5,2", 1)
			Model.AddComponent(c, "world_fan", 5, 3, 0)
			Model.AddWire(c, "7,2", "3,0", 2)
			local _, fan = PlotDevices.Evaluate(rec(c))
			t.ok(fan > 0.5, "fan speed " .. tostring(fan))
			-- gate: closed until the button is pressed
			local g = gateCircuit(true)
			local r = rec(g)
			local _, _, closed = PlotDevices.Evaluate(r)
			t.ok(not closed, "gate stays shut")
			for _, comp in pairs(g.comps) do
				if comp.type == "button" then comp.props.pressed = true end
			end
			r.bench.version = 2
			local _, _, open = PlotDevices.Evaluate(r)
			t.ok(open, "button lifts the gate")
		end,
		["evaluation never touches the bench circuit"] = function(t)
			local c = lampCircuit(true)
			local before = Model.Serialize(c)
			PlotDevices.Evaluate(rec(c))
			t.eq(game:GetService("HttpService"):JSONEncode(Model.Serialize(c)), game:GetService("HttpService"):JSONEncode(before), "unchanged")
		end,
	}
end
