-- CircuitVerse CircuitSolver
-- A compact nodal-analysis circuit simulator for Roblox.
--
-- * Every element is stamped as a conductance, a current source or a voltage-controlled current
--   source. Ideal voltage sources are modelled as Norton equivalents with a small internal
--   resistance, which keeps the system purely nodal (no extra branch unknowns).
-- * Non-linear parts (diodes, LEDs, transistors, regulators, op-amps, logic outputs) use
--   piecewise-linear models. Each time step re-solves until every device's operating region is
--   self-consistent (bounded by Config.Simulation.MaxNonlinearIterations).
-- * Capacitors and inductors use backward-Euler companion models, so RC/RL transients, 555
--   astable oscillators and filters evolve over time.
-- * A tiny conductance (gmin) from every node to ground keeps floating islands solvable.
--
-- This is deliberately NOT SPICE: no AC small-signal analysis, no exponential diode equation,
-- no device capacitances, no slew/bandwidth limits. SIMULATION.md lists every simplification.

local Shared = script.Parent.Parent.Shared
local Config = require(Shared.Config)
local Registry = require(Shared.ComponentRegistry)
local Model = require(script.Parent.CircuitModel)

local Solver = {}
Solver.__index = Solver

local GMIN = Config.Simulation.Gmin
local LED_VISIBLE = Config.Simulation.LedVisibleCurrent
local OFF_G = 1e-9
local MAX_ITER = Config.Simulation.MaxNonlinearIterations

----------------------------------------------------------------- linear algebra
-- Solves A x = z in place (A is a flat n*n array). Gaussian elimination with partial pivoting.
local function gaussSolve(A: { number }, z: { number }, n: number): ({ number }?, boolean)
	for col = 1, n do
		local piv, best = col, math.abs(A[(col - 1) * n + col])
		for r = col + 1, n do
			local v = math.abs(A[(r - 1) * n + col])
			if v > best then
				piv, best = r, v
			end
		end
		if best < 1e-18 then return nil, false end
		if piv ~= col then
			local ro, rp = (col - 1) * n, (piv - 1) * n
			for c = col, n do
				A[ro + c], A[rp + c] = A[rp + c], A[ro + c]
			end
			z[col], z[piv] = z[piv], z[col]
		end
		local rowc = (col - 1) * n
		local d = A[rowc + col]
		for r = col + 1, n do
			local rowr = (r - 1) * n
			local f = A[rowr + col] / d
			if f ~= 0 then
				for c = col, n do
					A[rowr + c] -= f * A[rowc + c]
				end
				z[r] -= f * z[col]
			end
		end
	end
	local x = table.create(n, 0)
	for r = n, 1, -1 do
		local rowr = (r - 1) * n
		local s = z[r]
		for c = r + 1, n do
			s -= A[rowr + c] * x[c]
		end
		x[r] = s / A[rowr + r]
	end
	return x, true
end
Solver._gaussSolve = gaussSolve

----------------------------------------------------------------- stamping context
-- Node index 0 is ground (the bench PSU negative terminal). Stamps to node 0 are dropped.
local Ctx = {}
Ctx.__index = Ctx

function Ctx:G(a: number, b: number, g: number)
	local n, A = self.n, self.A
	if a > 0 then
		A[(a - 1) * n + a] += g
	end
	if b > 0 then
		A[(b - 1) * n + b] += g
	end
	if a > 0 and b > 0 then
		A[(a - 1) * n + b] -= g
		A[(b - 1) * n + a] -= g
	end
end

-- current i flows from a to b THROUGH the element (leaves node a, enters node b)
function Ctx:I(a: number, b: number, i: number)
	if a > 0 then
		self.z[a] -= i
	end
	if b > 0 then
		self.z[b] += i
	end
end

-- current gm*(V(cp)-V(cn)) flows from op to on through the element
function Ctx:VCCS(op: number, on: number, cp: number, cn: number, gm: number)
	local n, A = self.n, self.A
	if op > 0 then
		if cp > 0 then
			A[(op - 1) * n + cp] += gm
		end
		if cn > 0 then
			A[(op - 1) * n + cn] -= gm
		end
	end
	if on > 0 then
		if cp > 0 then
			A[(on - 1) * n + cp] -= gm
		end
		if cn > 0 then
			A[(on - 1) * n + cn] += gm
		end
	end
end

-- Norton source: element between a(+) and b(-) that tries to hold V(a)-V(b) = v with resistance r.
function Ctx:Source(a: number, b: number, v: number, r: number)
	local g = 1 / r
	self:G(a, b, g)
	self:I(a, b, -g * v)
end

function Ctx:V(node: number): number
	if node == 0 then return 0 end
	return self.x[node] or 0
end

----------------------------------------------------------------- device models
-- Each builder returns a device table:
--   stamp(dev, ctx)     add the device's linearised equations for the current operating region
--   check(dev, ctx)     after a solve: update operating region, return true if it changed
--   commit(dev, ctx)    after convergence: update history (capacitor voltage...), outputs, failures
--   report(dev, ctx)    -> state table for UI/instruments: {i, v, p, on, level, failed, text}
local Builders = {}

local function diodeState(dev, ctx, a, k, vf, rs)
	-- forward piecewise-linear diode a->k
	local vak = ctx:V(a) - ctx:V(k)
	if dev.on then
		local i = (vak - vf) / rs
		if i < -1e-9 then return false end
		return true
	end
	return vak > vf + 1e-6
end

local function makeDiode(_node, a, k, vf, rs, extra)
	local d = { on = false, a = a, k = k, vf = vf, rs = rs, i = 0 }
	if extra then
		for key, v in pairs(extra) do
			d[key] = v
		end
	end
	return d
end

local function stampDiode(ctx, d)
	if d.failed then return end
	if d.on then
		local g = 1 / d.rs
		ctx:G(d.a, d.k, g)
		ctx:I(d.a, d.k, -g * d.vf)
	elseif d.zon then
		local g = 1 / d.rs
		ctx:G(d.k, d.a, g)
		ctx:I(d.k, d.a, -g * d.vz)
	else
		ctx:G(d.a, d.k, OFF_G)
	end
end

local function checkDiode(ctx, d): boolean
	if d.failed then return false end
	local changed = false
	local on = diodeState(d, ctx, d.a, d.k, d.vf, d.rs)
	if on ~= d.on then
		d.on = on
		changed = true
	end
	if d.vz then
		local vka = ctx:V(d.k) - ctx:V(d.a)
		local zon
		if d.zon then
			zon = (vka - d.vz) / d.rs > -1e-9
		else
			zon = vka > d.vz + 1e-6
		end
		if zon ~= d.zon then
			d.zon = zon
			changed = true
		end
	end
	return changed
end

local function diodeCurrent(ctx, d): number
	if d.failed then return 0 end
	if d.on then return (ctx:V(d.a) - ctx:V(d.k) - d.vf) / d.rs end
	if d.zon then return -((ctx:V(d.k) - ctx:V(d.a) - d.vz) / d.rs) end
	return (ctx:V(d.a) - ctx:V(d.k)) * OFF_G
end

Builders.resistor = function(c, P, persist)
	local a, b = P("1"), P("2")
	local dev = {}
	function dev.stamp(_, ctx)
		if persist.failed then
			ctx:G(a, b, OFF_G)
			return
		end
		ctx:G(a, b, 1 / c.props.resistance)
	end
	function dev.commit(_, ctx)
		local v = ctx:V(a) - ctx:V(b)
		local i = persist.failed and 0 or v / c.props.resistance
		local p = v * i
		if p > c.props.powerRating * 4 then
			persist.overheat = (persist.overheat or 0) + ctx.dt
			if persist.overheat > 0.5 and not persist.failed then
				persist.failed = "burnt open (dissipated " .. string.format("%.2f", p) .. " W, rated " .. c.props.powerRating .. " W)"
			end
		else
			persist.overheat = 0
		end
		dev.state = { v = v, i = i, p = p, failed = persist.failed, hot = p > c.props.powerRating }
	end
	return dev
end

Builders.pot = function(c, P)
	local a, w, b = P("A"), P("W"), P("B")
	local dev = {}
	function dev.stamp(_, ctx)
		local R, pos = c.props.resistance, c.props.position
		ctx:G(a, w, 1 / (R * pos + 1))
		ctx:G(w, b, 1 / (R * (1 - pos) + 1))
	end
	function dev.commit(_, ctx)
		local R, pos = c.props.resistance, c.props.position
		local i = (ctx:V(a) - ctx:V(w)) / (R * pos + 1)
		dev.state = { v = ctx:V(w) - ctx:V(b), i = i, p = 0 }
	end
	return dev
end

Builders.capacitor = function(c, P, persist)
	local pinA = c.props.polarized and "+" or "1"
	local pinB = c.props.polarized and "-" or "2"
	local a, b = P(pinA), P(pinB)
	persist.vprev = persist.vprev or 0
	local dev = {}
	function dev.stamp(_, ctx)
		if persist.failed then
			ctx:G(a, b, OFF_G)
			return
		end
		local g = c.props.capacitance / ctx.dt
		ctx:G(a, b, g)
		ctx:I(a, b, -g * persist.vprev)
	end
	function dev.commit(_, ctx)
		local v = ctx:V(a) - ctx:V(b)
		local i = persist.failed and 0 or c.props.capacitance * (v - persist.vprev) / ctx.dt
		persist.vprev = persist.failed and 0 or v
		if not persist.failed then
			if c.props.polarized and v < -1.5 then
				persist.failed = "bulged: reverse polarity (" .. string.format("%.1f", v) .. " V)"
			elseif math.abs(v) > c.props.maxVoltage * 1.15 then
				persist.failed = "failed: over-voltage (" .. string.format("%.1f", v) .. " V > " .. c.props.maxVoltage .. " V)"
			end
		end
		dev.state = { v = v, i = i, p = v * i, failed = persist.failed }
	end
	return dev
end

Builders.inductor = function(c, P, persist)
	local a, b = P("1"), P("2")
	persist.iprev = persist.iprev or 0
	local dev = {}
	local function coeffs(ctx)
		local lr = c.props.inductance / ctx.dt
		local g = 1 / (c.props.resistance + lr)
		return g, g * lr * persist.iprev
	end
	function dev.stamp(_, ctx)
		local g, ieq = coeffs(ctx)
		ctx:G(a, b, g)
		ctx:I(a, b, ieq)
	end
	function dev.commit(_, ctx)
		local g, ieq = coeffs(ctx)
		local v = ctx:V(a) - ctx:V(b)
		persist.iprev = g * v + ieq
		dev.state = { v = v, i = persist.iprev, p = v * persist.iprev }
	end
	return dev
end

Builders.fuse = function(c, P, persist)
	local a, b = P("1"), P("2")
	local dev = {}
	function dev.stamp(_, ctx)
		ctx:G(a, b, persist.failed and OFF_G or 20)
	end
	function dev.commit(_, ctx)
		local v = ctx:V(a) - ctx:V(b)
		local i = persist.failed and 0 or v * 20
		if not persist.failed and math.abs(i) > c.props.rating then
			persist.over = (persist.over or 0) + ctx.dt
			if persist.over > 0.05 then persist.failed = "blown (" .. string.format("%.2f", math.abs(i)) .. " A > " .. c.props.rating .. " A)" end
		else
			persist.over = 0
		end
		dev.state = { v = v, i = i, p = v * i, failed = persist.failed }
	end
	return dev
end

Builders.transformer = function(c, P)
	local p1, p2, s1, s2 = P("P1"), P("P2"), P("S1"), P("S2")
	local dev = {}
	local G = 10
	function dev.stamp(_, ctx)
		ctx:G(p1, p2, 1 / 1000)
		ctx:G(s1, s2, G)
		ctx:VCCS(s1, s2, p1, p2, -G * c.props.ratio)
	end
	function dev.commit(_, ctx)
		dev.state = { v = ctx:V(s1) - ctx:V(s2), i = 0, p = 0 }
	end
	return dev
end

local function addDiodeDevice(c, P, persist, aPin, kPin, vf, rs, isLed, zener)
	local d = makeDiode(nil, P(aPin), P(kPin), vf, rs, { vz = zener })
	d.failed = persist.failed
	local dev = { diodes = { d } }
	function dev.stamp(_, ctx)
		d.failed = persist.failed
		stampDiode(ctx, d)
	end
	function dev.check(_, ctx)
		return checkDiode(ctx, d)
	end
	function dev.commit(_, ctx)
		local i = diodeCurrent(ctx, d)
		local v = ctx:V(d.a) - ctx:V(d.k)
		local limit = isLed and c.props.burnCurrent or c.props.maxCurrent
		if not persist.failed and math.abs(i) > limit then
			persist.over = (persist.over or 0) + ctx.dt
			if persist.over > (isLed and 0.15 or 0.3) then
				persist.failed = (isLed and "burnt out" or "failed") .. " (" .. string.format("%.0f", math.abs(i) * 1000) .. " mA)"
			end
		else
			persist.over = 0
		end
		local level = 0
		local lit = isLed and not persist.failed and i >= LED_VISIBLE
		if lit then level = math.clamp(i / 0.015, 0, 1.4) end
		-- plain diodes report conduction; LEDs report light, which needs a real current
		local on = if isLed then lit else (d.on or d.zon) == true
		dev.state = { v = v, i = i, p = v * i, on = on, level = level, failed = persist.failed, reverse = isLed and v < -0.5 }
	end
	return dev
end

Builders.diode = function(c, P, persist)
	return addDiodeDevice(c, P, persist, "A", "K", c.props.vf, c.props.rs, false)
end
Builders.zener = function(c, P, persist)
	return addDiodeDevice(c, P, persist, "A", "K", c.props.vf, c.props.rs, false, c.props.vz)
end
Builders.led = function(c, P, persist)
	return addDiodeDevice(c, P, persist, "A", "K", c.props.vf, c.props.rs, true)
end

-- Multi-LED packages (RGB, 7-seg): one diode per channel sharing a cathode node.
local function multiLed(c, P, persist, channels, kNode)
	local diodes = {}
	persist.failedCh = persist.failedCh or {}
	for _, ch in ipairs(channels) do
		local d = makeDiode(nil, P(ch[1]), kNode, ch[2], c.props.rs or 15)
		d.name = ch[1]
		table.insert(diodes, d)
	end
	local dev = { diodes = diodes }
	function dev.stamp(_, ctx)
		for _, d in ipairs(diodes) do
			d.failed = persist.failedCh[d.name]
			stampDiode(ctx, d)
		end
	end
	function dev.check(_, ctx)
		local ch = false
		for _, d in ipairs(diodes) do
			if checkDiode(ctx, d) then ch = true end
		end
		return ch
	end
	function dev.commit(_, ctx)
		local levels, total = {}, 0
		local failedText = nil
		for _, d in ipairs(diodes) do
			local i = diodeCurrent(ctx, d)
			total += math.max(i, 0)
			if not persist.failedCh[d.name] and i > (c.props.burnCurrent or 0.06) then persist.failedCh[d.name] = "burnt out" end
			if persist.failedCh[d.name] then failedText = "segment/channel " .. d.name .. " burnt out" end
			levels[d.name] = (not persist.failedCh[d.name] and i > 0) and math.clamp(i / 0.015, 0, 1.4) or 0
		end
		dev.state = { i = total, v = 0, p = 0, levels = levels, failed = failedText }
	end
	return dev
end

Builders.rgbled = function(c, P, persist)
	return multiLed(c, P, persist, { { "R", 1.9 }, { "G", 2.8 }, { "B", 2.9 } }, P("K"))
end

Builders.sevenseg = function(c, P, persist)
	local com, com2 = P("COM"), P("COM2")
	local inner = multiLed(c, P, persist, {
		{ "A", c.props.vf },
		{ "B", c.props.vf },
		{ "C", c.props.vf },
		{ "D", c.props.vf },
		{ "E", c.props.vf },
		{ "F", c.props.vf },
		{ "G", c.props.vf },
		{ "DP", c.props.vf },
	}, com)
	local baseStamp = inner.stamp
	function inner.stamp(dev, ctx)
		ctx:G(com, com2, 100) -- both COM pins are bonded inside the package
		baseStamp(dev, ctx)
	end
	return inner
end

-- Bipolar transistor, polarity +1 = NPN, -1 = PNP.
local function bjt(c, P, pol)
	local e, b, col = P("E"), P("B"), P("C")
	local beta, vbe = c.props.beta, c.props.vbe
	local rbe = 50
	local gbe = 1 / rbe
	local gm = beta * gbe
	local rsat, vsat = 2, 0.1
	-- junction nodes oriented so that "forward" is positive
	local ja, jk = b, e
	local ca, ce = col, e -- current flows ca -> ce in active mode
	if pol < 0 then
		ja, jk = e, b
		ca, ce = e, col
	end
	local dev = { mode = "off" } -- off | active | sat
	function dev.stamp(_, ctx)
		ctx:G(col, e, OFF_G)
		if dev.mode == "off" then
			ctx:G(ja, jk, OFF_G)
			return
		end
		ctx:G(ja, jk, gbe)
		ctx:I(ja, jk, -gbe * vbe)
		if dev.mode == "active" then
			ctx:VCCS(ca, ce, ja, jk, gm)
			ctx:I(ca, ce, -gm * vbe)
		else
			ctx:G(ca, ce, 1 / rsat)
			ctx:I(ca, ce, -vsat / rsat)
		end
	end
	function dev.check(_, ctx)
		local vj = ctx:V(ja) - ctx:V(jk)
		local vce = ctx:V(ca) - ctx:V(ce)
		local ib = (vj - vbe) * gbe
		local new = dev.mode
		if dev.mode == "off" then
			if vj > vbe + 1e-6 then new = "active" end
		else
			if ib < -1e-9 then
				new = "off"
			elseif dev.mode == "active" and vce < vsat then
				new = "sat"
			elseif dev.mode == "sat" then
				local icsat = (vce - vsat) / rsat
				if icsat > beta * ib then new = "active" end
			end
		end
		if new ~= dev.mode then
			dev.mode = new
			return true
		end
		return false
	end
	function dev.commit(_, ctx)
		local vj = ctx:V(ja) - ctx:V(jk)
		local vce = ctx:V(ca) - ctx:V(ce)
		local ib = dev.mode == "off" and 0 or math.max(0, (vj - vbe) * gbe)
		local ic = 0
		if dev.mode == "active" then
			ic = gm * (vj - vbe)
		elseif dev.mode == "sat" then
			ic = (vce - vsat) / rsat
		end
		dev.state = { v = vce * pol, i = ic, ib = ib, p = vce * ic, mode = dev.mode, on = dev.mode ~= "off" }
	end
	return dev
end
Builders.npn = function(c, P)
	return bjt(c, P, 1)
end
Builders.pnp = function(c, P)
	return bjt(c, P, -1)
end

-- MOSFET switch model: off below threshold, otherwise a resistance that falls with overdrive.
local function mosfet(c, P, pol)
	local s, g, d = P("S"), P("G"), P("D")
	local dev = { g = OFF_G }
	local function target(ctx)
		local vgs = (ctx:V(g) - ctx:V(s)) * pol
		local over = vgs - c.props.vth
		if over <= 0 then return OFF_G end
		return math.min(1 / c.props.ron, c.props.k * over)
	end
	function dev.stamp(_, ctx)
		ctx:G(d, s, dev.g)
	end
	function dev.check(_, ctx)
		local t = target(ctx)
		if math.abs(t - dev.g) > math.max(1e-6, 0.01 * t) then
			dev.g = (dev.g < 1e-6 or t < 1e-6) and t or (dev.g + t) / 2
			return true
		end
		return false
	end
	function dev.commit(_, ctx)
		local vds = ctx:V(d) - ctx:V(s)
		dev.state = { v = vds * pol, i = vds * dev.g * pol, p = vds * vds * dev.g, on = dev.g > 1e-4, vgs = (ctx:V(g) - ctx:V(s)) * pol }
	end
	return dev
end
Builders.nmos = function(c, P)
	return mosfet(c, P, 1)
end
Builders.pmos = function(c, P)
	return mosfet(c, P, -1)
end

Builders.regulator = function(c, P)
	local vin, gnd, out = P("IN"), P("GND"), P("OUT")
	local G = 20
	local dev = { mode = "off" } -- reg | drop | off
	function dev.stamp(_, ctx)
		ctx:G(vin, gnd, 1 / 2000) -- quiescent current
		ctx:G(out, gnd, OFF_G)
		if dev.mode == "reg" then
			-- pass element: current IN->OUT = G * (Vgnd + vout - Vout)
			ctx:VCCS(vin, out, gnd, out, G)
			ctx:I(vin, out, G * c.props.vout)
		elseif dev.mode == "drop" then
			ctx:G(vin, out, 1 / 0.5)
			ctx:I(vin, out, -c.props.dropout / 0.5)
		end
	end
	function dev.check(_, ctx)
		local vi = ctx:V(vin) - ctx:V(gnd)
		local vo = ctx:V(out) - ctx:V(gnd)
		local new
		if vi < 0.5 then
			new = "off"
		elseif vi - c.props.dropout >= c.props.vout then
			new = "reg"
			if dev.mode == "reg" and G * (c.props.vout - vo) < -1e-6 then new = "off" end
		else
			new = (vi - vo - c.props.dropout) > -1e-6 and "drop" or "off"
			if dev.mode ~= "drop" and vi > c.props.dropout then new = "drop" end
		end
		if new ~= dev.mode then
			dev.mode = new
			return true
		end
		return false
	end
	function dev.commit(_, ctx)
		local vo = ctx:V(out) - ctx:V(gnd)
		local vi = ctx:V(vin) - ctx:V(gnd)
		local i = 0
		if dev.mode == "reg" then
			i = G * (c.props.vout - vo)
		elseif dev.mode == "drop" then
			i = (vi - vo - c.props.dropout) / 0.5
		end
		dev.state = {
			v = vo,
			i = i,
			p = (vi - vo) * i,
			mode = dev.mode,
			hot = (vi - vo) * i > 1.5,
			text = dev.mode == "drop" and "In dropout: input too low to regulate" or nil,
		}
	end
	return dev
end

-- Op-amp section: high-gain VCVS (Norton output) clamped to the supply rails.
local function opampSection(ctx, sec, A)
	local G = 0.1
	if not sec.powered then
		ctx:G(sec.out, sec.gnd, OFF_G)
		return
	end
	ctx:G(sec.inp, sec.gnd, 1e-7)
	ctx:G(sec.inn, sec.gnd, 1e-7)
	ctx:G(sec.out, sec.gnd, G)
	if sec.clamp then
		ctx:I(sec.out, sec.gnd, -G * sec.clamp)
	else
		ctx:VCCS(sec.out, sec.gnd, sec.inp, sec.inn, -G * A)
	end
end

local function opampCheck(ctx, sec, A): boolean
	local vcc = ctx:V(sec.vcc) - ctx:V(sec.gnd)
	local powered = vcc > 3
	local changed = powered ~= sec.powered
	sec.powered = powered
	if not powered then return changed end
	local hi, lo = vcc - 1.5, 0.02
	-- open-loop target; with negative feedback this converges to the closed-loop output
	local want = A * (ctx:V(sec.inp) - ctx:V(sec.inn))
	local clamp = nil
	if want > hi then
		clamp = hi
	elseif want < lo then
		clamp = lo
	end
	if clamp ~= sec.clamp then
		sec.clamp = clamp
		changed = true
	end
	return changed
end

Builders.opamp2 = function(c, P)
	local gnd, vcc = P("GND"), P("VCC")
	local secs = {
		{ inp = P("IN1+"), inn = P("IN1-"), out = P("OUT1"), gnd = gnd, vcc = vcc },
		{ inp = P("IN2+"), inn = P("IN2-"), out = P("OUT2"), gnd = gnd, vcc = vcc },
	}
	local dev = {}
	function dev.stamp(_, ctx)
		ctx:G(vcc, gnd, 1 / 5000)
		for _, s in ipairs(secs) do
			opampSection(ctx, s, c.props.gain)
		end
	end
	function dev.check(_, ctx)
		local ch = false
		for _, s in ipairs(secs) do
			if opampCheck(ctx, s, c.props.gain) then ch = true end
		end
		return ch
	end
	function dev.commit(_, ctx)
		dev.state = {
			v = ctx:V(secs[1].out) - ctx:V(gnd),
			v2 = ctx:V(secs[2].out) - ctx:V(gnd),
			i = 0,
			p = 0,
			on = secs[1].powered,
			text = not secs[1].powered and "Unpowered: connect VCC (pin 8) and GND (pin 4)" or nil,
		}
	end
	return dev
end

Builders.comparator2 = function(_c, P)
	local gnd, vcc = P("GND"), P("VCC")
	local secs = {
		{ inp = P("IN1+"), inn = P("IN1-"), out = P("OUT1"), low = false },
		{ inp = P("IN2+"), inn = P("IN2-"), out = P("OUT2"), low = false },
	}
	local dev = {}
	local function powered(ctx)
		return ctx:V(vcc) - ctx:V(gnd) > 2
	end
	function dev.stamp(_, ctx)
		ctx:G(vcc, gnd, 1 / 10000)
		for _, s in ipairs(secs) do
			ctx:G(s.out, gnd, s.low and (1 / 20) or OFF_G)
		end
	end
	function dev.check(_, ctx)
		local ch = false
		local pw = powered(ctx)
		for _, s in ipairs(secs) do
			local low = pw and (ctx:V(s.inn) > ctx:V(s.inp))
			if low ~= s.low then
				s.low = low
				ch = true
			end
		end
		return ch
	end
	function dev.commit(_, ctx)
		dev.state = { v = ctx:V(secs[1].out) - ctx:V(gnd), i = 0, p = 0, on = powered(ctx) }
	end
	return dev
end

Builders.timer555 = function(_c, P, persist)
	local gnd, trig, out, rst, thr, dis, vcc = P("GND"), P("TRIG"), P("OUT"), P("RESET"), P("THR"), P("DIS"), P("VCC")
	persist.q = persist.q or false
	local dev = {}
	local function compute(ctx)
		local vs = ctx:V(vcc) - ctx:V(gnd)
		if vs < 4.5 * 0.5 then return false, false end
		local q = persist.q
		if ctx:V(rst) - ctx:V(gnd) < 0.7 then return true, false end
		local vt, vh = ctx:V(trig) - ctx:V(gnd), ctx:V(thr) - ctx:V(gnd)
		if vt < vs / 3 then
			q = true
		elseif vh > 2 * vs / 3 then
			q = false
		end
		return true, q
	end
	function dev.stamp(_, ctx)
		ctx:G(vcc, gnd, 1 / 1000) -- ~5 mA quiescent at 5 V
		ctx:G(trig, gnd, 1e-8)
		ctx:G(thr, gnd, 1e-8)
		local vs = ctx:V(vcc) - ctx:V(gnd)
		if dev.powered then
			ctx:Source(out, gnd, persist.q and math.max(vs - 1.7, 0) or 0, 10)
			ctx:G(dis, gnd, persist.q and OFF_G or (1 / 10))
		else
			ctx:G(out, gnd, OFF_G)
			ctx:G(dis, gnd, OFF_G)
		end
	end
	function dev.check(_, ctx)
		local pw, q = compute(ctx)
		local changed = (pw ~= dev.powered) or (q ~= persist.q)
		dev.powered = pw
		persist.q = q
		dev.lastVs = ctx:V(vcc) - ctx:V(gnd)
		return changed
	end
	function dev.commit(_, ctx)
		dev.state = { v = ctx:V(out) - ctx:V(gnd), i = 0, p = 0, on = persist.q, text = not dev.powered and "Unpowered: pin 8 = VCC, pin 1 = GND" or nil }
	end
	return dev
end

-- Logic ICs (74HC family): CMOS inputs, push-pull outputs, edge-triggered flip-flops and a counter.
local gateOps = {
	AND = function(a, b)
		return a and b
	end,
	OR = function(a, b)
		return a or b
	end,
	XOR = function(a, b)
		return a ~= b
	end,
	NAND = function(a, b)
		return not (a and b)
	end,
	NOR = function(a, b)
		return not (a or b)
	end,
	NOT = function(a)
		return not a
	end,
}
Builders.logicic = function(c, P, persist)
	local def = Registry.Get(c.type)
	local gnd, vcc = P("GND"), P("VCC")
	persist.outs = persist.outs or {}
	persist.ff = persist.ff or {}
	persist.count = persist.count or 0
	persist.prevClk = persist.prevClk or {}
	local outs = persist.outs
	local outPins = {}
	local inPins = {}
	if def.gates then
		for _, g in ipairs(def.gates) do
			outPins[g.out] = true
			for _, i in ipairs(g.ins) do
				inPins[i] = true
			end
		end
	end
	if def.flops then
		for _, f in ipairs(def.flops) do
			outPins[f.q] = true
			outPins[f.qn] = true
			for _, k in ipairs({ f.d, f.clk, f.clr, f.pre }) do
				inPins[k] = true
			end
		end
	end
	if def.counter then
		for _, k in ipairs({ "QA", "QB", "QC", "QD", "RCO" }) do
			outPins[k] = true
		end
		for _, k in ipairs({ "CLR", "CLK", "A", "B", "C", "D", "ENP", "LOAD", "ENT" }) do
			inPins[k] = true
		end
	end
	local dev = {}
	local function level(ctx, pin)
		local vs = ctx:V(vcc) - ctx:V(gnd)
		return (ctx:V(P(pin)) - ctx:V(gnd)) > vs / 2
	end
	local function evaluate(ctx)
		local vs = ctx:V(vcc) - ctx:V(gnd)
		local new = {}
		if vs < 2 then return nil end
		if def.gates then
			for _, g in ipairs(def.gates) do
				local a = level(ctx, g.ins[1])
				local b = g.ins[2] and level(ctx, g.ins[2]) or false
				new[g.out] = gateOps[g.op](a, b)
			end
		end
		if def.flops then
			for idx, f in ipairs(def.flops) do
				local q = persist.ff[idx] or false
				if not level(ctx, f.clr) then
					q = false
				elseif not level(ctx, f.pre) then
					q = true
				end
				new[f.q] = q
				new[f.qn] = not q
				dev.pendingFF = dev.pendingFF or {}
				dev.pendingFF[idx] = q
			end
		end
		if def.counter then
			local n = persist.count
			if not level(ctx, "CLR") then n = 0 end
			persist.count = n
			new.QA = bit32.band(n, 1) ~= 0
			new.QB = bit32.band(n, 2) ~= 0
			new.QC = bit32.band(n, 4) ~= 0
			new.QD = bit32.band(n, 8) ~= 0
			new.RCO = level(ctx, "ENT") and n == 15
		end
		return new
	end
	function dev.beginStep(_, ctx)
		-- edge detection uses the converged voltages of the previous step
		local vs = ctx:V(vcc) - ctx:V(gnd)
		if vs < 2 then return end
		if def.flops then
			for idx, f in ipairs(def.flops) do
				local clk = level(ctx, f.clk)
				if clk and not persist.prevClk[idx] and level(ctx, f.clr) and level(ctx, f.pre) then persist.ff[idx] = level(ctx, f.d) end
				persist.prevClk[idx] = clk
			end
		end
		if def.counter then
			local clk = level(ctx, "CLK")
			if clk and not persist.prevClk.c and level(ctx, "CLR") then
				if not level(ctx, "LOAD") then
					local v = 0
					if level(ctx, "A") then
						v += 1
					end
					if level(ctx, "B") then
						v += 2
					end
					if level(ctx, "C") then
						v += 4
					end
					if level(ctx, "D") then
						v += 8
					end
					persist.count = v
				elseif level(ctx, "ENP") and level(ctx, "ENT") then
					persist.count = (persist.count + 1) % 16
				end
			end
			persist.prevClk.c = clk
		end
	end
	function dev.stamp(_, ctx)
		ctx:G(vcc, gnd, 1 / 20000)
		local vs = ctx:V(vcc) - ctx:V(gnd)
		for pin in pairs(inPins) do
			ctx:G(P(pin), gnd, 1e-8)
		end
		for pin in pairs(outPins) do
			local o = outs[pin]
			if o == nil or vs < 2 then
				ctx:G(P(pin), gnd, OFF_G)
			else
				ctx:Source(P(pin), gnd, o and vs or 0, 50)
			end
		end
	end
	function dev.check(_, ctx)
		local new = evaluate(ctx)
		local changed = false
		for pin in pairs(outPins) do
			local v = new and new[pin]
			if new == nil then v = nil end
			if outs[pin] ~= v then
				outs[pin] = v
				changed = true
			end
		end
		return changed
	end
	function dev.commit(_, ctx)
		local vs = ctx:V(vcc) - ctx:V(gnd)
		local floating = {}
		dev.state = {
			v = vs,
			i = 0,
			p = 0,
			on = vs >= 2,
			outs = table.clone(outs),
			count = persist.count,
			text = vs < 2 and "Unpowered: connect VCC and GND" or nil,
			floating = floating,
		}
	end
	return dev
end

Builders.button = function(c, P)
	local a1, b1, a2, b2 = P("A1"), P("B1"), P("A2"), P("B2")
	local dev = {}
	function dev.stamp(_, ctx)
		ctx:G(a1, a2, 100)
		ctx:G(b1, b2, 100)
		ctx:G(a1, b1, c.props.pressed and 20 or OFF_G)
	end
	function dev.commit(_, ctx)
		dev.state = { v = ctx:V(a1) - ctx:V(b1), i = 0, p = 0, on = c.props.pressed }
	end
	return dev
end

Builders.spdt = function(c, P)
	local a, com, b = P("A"), P("COM"), P("B")
	local dev = {}
	function dev.stamp(_, ctx)
		local pos = c.props.position >= 0.5
		ctx:G(com, a, pos and OFF_G or 20)
		ctx:G(com, b, pos and 20 or OFF_G)
	end
	function dev.commit(_, _ctx)
		dev.state = { v = 0, i = 0, p = 0, on = c.props.position >= 0.5 }
	end
	return dev
end

Builders.relay = function(c, P, persist)
	local c1, c2, com, no, nc = P("C1"), P("C2"), P("COM"), P("NO"), P("NC")
	persist.energized = persist.energized or false
	local dev = {}
	function dev.stamp(_, ctx)
		ctx:G(c1, c2, 1 / c.props.coilResistance)
		ctx:G(com, no, persist.energized and 20 or OFF_G)
		ctx:G(com, nc, persist.energized and OFF_G or 20)
	end
	function dev.commit(_, ctx)
		local i = (ctx:V(c1) - ctx:V(c2)) / c.props.coilResistance
		-- simple hysteresis: pull-in at pullIn, drop-out at 40 % of it
		if math.abs(i) > c.props.pullIn then
			persist.energized = true
		elseif math.abs(i) < c.props.pullIn * 0.4 then
			persist.energized = false
		end
		dev.state = { v = ctx:V(c1) - ctx:V(c2), i = i, p = 0, on = persist.energized }
	end
	return dev
end

Builders.load = function(c, P)
	local a, b = P("+"), P("-")
	local def = Registry.Get(c.type)
	local dev = {}
	function dev.stamp(_, ctx)
		ctx:G(a, b, 1 / c.props.resistance)
	end
	function dev.commit(_, ctx)
		local v = ctx:V(a) - ctx:V(b)
		local i = v / c.props.resistance
		local active = math.abs(i) > c.props.threshold
		dev.state = {
			v = v,
			i = i,
			p = v * i,
			on = active,
			level = active and math.clamp(math.abs(v) / 6, 0, 1.5) or 0,
			kind = def.loadKind,
			dir = v >= 0 and 1 or -1,
		}
	end
	return dev
end

Builders.battery = function(c, P)
	local pos, neg = P("+"), P("-")
	local dev = {}
	function dev.stamp(_, ctx)
		ctx:Source(pos, neg, c.props.voltage, c.props.internalResistance)
	end
	function dev.commit(_, ctx)
		local vt = ctx:V(pos) - ctx:V(neg)
		local i = (c.props.voltage - vt) / c.props.internalResistance -- current delivered
		dev.state = {
			v = vt,
			i = i,
			p = vt * i,
			short = i > c.props.maxCurrent,
			text = i > c.props.maxCurrent and string.format("Short circuit! Battery delivering %.2f A", i) or nil,
		}
	end
	return dev
end

-- Sensors -------------------------------------------------------------------------------------
Builders.ldr = function(c, P)
	local a, b = P("1"), P("2")
	local dev = {}
	local function R()
		return 1e6 * 1e-3 ^ c.props.light
	end
	function dev.stamp(_, ctx)
		ctx:G(a, b, 1 / R())
	end
	function dev.commit(_, ctx)
		local v = ctx:V(a) - ctx:V(b)
		dev.state = { v = v, i = v / R(), p = 0, r = R() }
	end
	return dev
end

Builders.thermistor = function(c, P)
	local a, b = P("1"), P("2")
	local dev = {}
	local function R()
		local T = c.props.temperature + 273.15
		return c.props.r25 * math.exp(c.props.beta * (1 / T - 1 / 298.15))
	end
	function dev.stamp(_, ctx)
		ctx:G(a, b, 1 / R())
	end
	function dev.commit(_, ctx)
		local v = ctx:V(a) - ctx:V(b)
		dev.state = { v = v, i = v / R(), p = 0, r = R() }
	end
	return dev
end

local function poweredSensor(_c, P, vccPin, gndPin, minV, drawOhms)
	local vcc, gnd = P(vccPin), P(gndPin)
	return vcc, gnd, function(ctx)
		return ctx:V(vcc) - ctx:V(gnd) >= minV
	end, drawOhms
end

Builders.tempsensor = function(c, P)
	local vcc, gnd, powered = poweredSensor(c, P, "VS", "GND", 2.7)
	local out = P("VOUT")
	local dev = { pw = false }
	function dev.stamp(_, ctx)
		ctx:G(vcc, gnd, 1 / 100000)
		if dev.pw then
			ctx:Source(out, gnd, 0.5 + 0.01 * c.props.temperature, 100)
		else
			ctx:G(out, gnd, OFF_G)
		end
	end
	function dev.check(_, ctx)
		local p = powered(ctx)
		if p ~= dev.pw then
			dev.pw = p
			return true
		end
		return false
	end
	function dev.commit(_, ctx)
		dev.state = { v = ctx:V(out) - ctx:V(gnd), i = 0, p = 0, on = dev.pw }
	end
	return dev
end

Builders.digitalsensor = function(c, P)
	local def = Registry.Get(c.type)
	local vcc, gnd, powered = poweredSensor(c, P, "VCC", "GND", 2.7)
	local out = P("OUT")
	local dev = { pw = false }
	local function active()
		return (c.props.magnet == true) or (c.props.motion == true)
	end
	function dev.stamp(_, ctx)
		ctx:G(vcc, gnd, 1 / 2000)
		if dev.pw then
			local high = active()
			if def.activeLow then high = not high end
			ctx:Source(out, gnd, high and (ctx:V(vcc) - ctx:V(gnd)) or 0, 100)
		else
			ctx:G(out, gnd, OFF_G)
		end
	end
	function dev.check(_, ctx)
		local p = powered(ctx)
		if p ~= dev.pw then
			dev.pw = p
			return true
		end
		return false
	end
	function dev.commit(_, ctx)
		dev.state = { v = ctx:V(out) - ctx:V(gnd), i = 0, p = 0, on = dev.pw and active() }
	end
	return dev
end

Builders.irdistance = function(c, P)
	local vcc, gnd, powered = poweredSensor(c, P, "VCC", "GND", 4)
	local out = P("VOUT")
	local dev = { pw = false }
	function dev.stamp(_, ctx)
		ctx:G(vcc, gnd, 1 / 170) -- ~30 mA
		if dev.pw then
			ctx:Source(out, gnd, math.clamp(27 / math.max(c.props.distance, 8), 0.3, 3.1), 200)
		else
			ctx:G(out, gnd, OFF_G)
		end
	end
	function dev.check(_, ctx)
		local p = powered(ctx)
		if p ~= dev.pw then
			dev.pw = p
			return true
		end
		return false
	end
	function dev.commit(_, ctx)
		dev.state = { v = ctx:V(out) - ctx:V(gnd), i = 0, p = 0, on = dev.pw }
	end
	return dev
end

-- Peripherals whose data path is a protocol (pulse timing, I2C) rather than a voltage.
-- Electrically they are a supply load; the MCU runtime talks to them through Solver:FindPeripheral.
local function supplyOnly(vccPin, gndPin, ohms, minV)
	return function(_c, P)
		local vcc, gnd = P(vccPin), P(gndPin)
		local dev = { peripheral = true, vccNode = vcc, gndNode = gnd }
		function dev.stamp(_, ctx)
			ctx:G(vcc, gnd, 1 / ohms)
		end
		function dev.commit(_, ctx)
			local v = ctx:V(vcc) - ctx:V(gnd)
			dev.powered = v >= minV
			dev.state = { v = v, i = v / ohms, p = v * v / ohms, on = dev.powered, text = (not dev.powered) and "Unpowered: check VCC and GND" or nil }
		end
		return dev
	end
end
Builders.ultrasonic = supplyOnly("VCC", "GND", 330, 4.5)
Builders.busdevice = supplyOnly("VCC", "GND", 1000, 2.7)
Builders.servo = supplyOnly("V+", "GND", 250, 4)
Builders.stepper = function(c, P, persist)
	local base = supplyOnly("VCC", "GND", 100, 4.5)(c, P, persist)
	local ins = { P("IN1"), P("IN2"), P("IN3"), P("IN4") }
	persist.steps = persist.steps or 0
	persist.phase = persist.phase or 0
	local baseStamp, baseCommit = base.stamp, base.commit
	function base.stamp(dev, ctx)
		baseStamp(dev, ctx)
		for _, n in ipairs(ins) do
			ctx:G(n, base.gndNode, 1 / 5000)
		end
	end
	function base.commit(dev, ctx)
		baseCommit(dev, ctx)
		-- read which coil is energised; full-step sequence 1->2->3->4
		local active = 0
		for idx, n in ipairs(ins) do
			if ctx:V(n) - ctx:V(base.gndNode) > 2 then active = (active == 0) and idx or -1 end
		end
		if dev.powered and active > 0 and active ~= persist.phase then
			if persist.phase > 0 then
				local diff = (active - persist.phase) % 4
				if diff == 1 then
					persist.steps += 1
				elseif diff == 3 then
					persist.steps -= 1
				end
			end
			persist.phase = active
		end
		dev.state.steps = persist.steps
		dev.state.angle = (persist.steps % 2048) / 2048 * 360
	end
	return base
end

-- Microcontroller / SBC / FPGA board: GPIO drivers controlled by the attached runtime.
Builders.mcu = function(c, P, _persist, sim)
	local def = Registry.Get(c.type)
	local logicV = def.mcu.logicV
	local gnd = P("GND")
	local pins = {}
	for _, p in ipairs(def.pins) do
		if p.gpio then table.insert(pins, p.name) end
	end
	local dev = { board = true }
	function dev.stamp(_, ctx)
		-- on-board regulators, powered from USB
		if def.pins[Registry.PinIndex(def, "5V") or 0] then ctx:Source(P("5V"), gnd, 5, 0.2) end
		if Registry.PinIndex(def, "3V3") then ctx:Source(P("3V3"), gnd, 3.3, 0.5) end
		local drives = sim.pinDrive[c.id]
		for _, name in ipairs(pins) do
			local d = drives and drives[name]
			local node = P(name)
			if d and d.mode == "out" then
				ctx:Source(node, gnd, d.level and logicV or 0, 25)
			elseif d and d.mode == "pwm" then
				ctx:Source(node, gnd, logicV * math.clamp(d.duty or 0, 0, 1), 25)
			elseif d and d.mode == "pullup" then
				ctx:Source(node, gnd, logicV, 35000)
			else
				ctx:G(node, gnd, 1e-8) -- high impedance input
			end
		end
	end
	function dev.commit(_, ctx)
		local warnings = {}
		local drives = sim.pinDrive[c.id]
		for _, name in ipairs(pins) do
			local d = drives and drives[name]
			if d and (d.mode == "out" or d.mode == "pwm") then
				local target = d.mode == "out" and (d.level and logicV or 0) or logicV * (d.duty or 0)
				local i = (target - (ctx:V(P(name)) - ctx:V(gnd))) / 25
				if math.abs(i) > 0.04 then
					table.insert(
						warnings,
						string.format(
							"%s is %s %.0f mA (max 40 mA). Add a resistor or a transistor driver.",
							name,
							i > 0 and "sourcing" or "sinking",
							math.abs(i) * 1000
						)
					)
				end
			end
		end
		dev.state = { v = logicV, i = 0, p = 0, on = true, warnings = warnings }
	end
	return dev
end

----------------------------------------------------------------- simulator object
export type Sim = typeof(setmetatable({} :: any, Solver))

function Solver.new()
	local self = setmetatable({}, Solver)
	self.time = 0
	self.persist = {} -- per component id: history that survives topology rebuilds
	self.pinDrive = {} -- [boardCompId][pinName] = {mode, level, duty}
	self.devices = {}
	self.x = {}
	self.n = 0
	self.converged = true
	self.stats = { iterations = 0, solves = 0 }
	return self
end

-- (Re)compile the device list from the circuit. Call whenever topology or props change.
function Solver:SetCircuit(circuit)
	self.circuit = circuit
	local nets = Model.BuildNets(circuit)
	self.nets = nets
	-- ground = net of the bench PSU negative terminal
	local groundNet = nets.netOf("PSU:-")
	local nodeOf = {}
	local n = 0
	for i = 1, nets.count do
		if i == groundNet then
			nodeOf[i] = 0
		else
			n += 1
			nodeOf[i] = n
		end
	end
	self.nodeOf = nodeOf
	self.n = n
	self.groundNet = groundNet
	local oldX = self.x
	self.x = table.create(n, 0)
	for i = 1, math.min(#oldX, n) do
		self.x[i] = oldX[i]
	end
	local devices = {}
	-- bench instruments
	local bench = circuit.bench
	local psuP, psuN = nodeOf[nets.netOf("PSU:+")], nodeOf[nets.netOf("PSU:-")]
	local psu = { mode = "cv", id = "PSU" }
	function psu.stamp(_, ctx)
		if not bench.psuOn then
			ctx:G(psuP, psuN, OFF_G)
			return
		end
		if psu.mode == "cv" then
			ctx:Source(psuP, psuN, bench.psuVoltage, 0.01)
		else
			ctx:G(psuP, psuN, 1e-6)
			ctx:I(psuN, psuP, bench.psuCurrentLimit) -- current-limited: pushes limit into +
		end
	end
	function psu.check(_, ctx)
		if not bench.psuOn then return false end
		local vt = ctx:V(psuP) - ctx:V(psuN)
		local new = psu.mode
		if psu.mode == "cv" then
			if (bench.psuVoltage - vt) / 0.01 > bench.psuCurrentLimit then new = "cc" end
		else
			if vt > bench.psuVoltage then new = "cv" end
		end
		if new ~= psu.mode then
			psu.mode = new
			return true
		end
		return false
	end
	function psu.commit(_, ctx)
		local vt = ctx:V(psuP) - ctx:V(psuN)
		local i = 0
		if bench.psuOn then i = psu.mode == "cv" and (bench.psuVoltage - vt) / 0.01 or bench.psuCurrentLimit end
		psu.state = {
			v = vt,
			i = i,
			p = vt * i,
			mode = psu.mode,
			on = bench.psuOn,
			text = (bench.psuOn and psu.mode == "cc") and "PSU in current limit (CC). Is the output shorted?" or nil,
		}
	end
	table.insert(devices, psu)
	local genP, genN = nodeOf[nets.netOf("GEN:OUT")], nodeOf[nets.netOf("GEN:GND")]
	local gen = { id = "GEN" }
	function gen.value(t)
		if not bench.genOn then return 0 end
		local ph = (t * bench.genFreq) % 1
		local w
		if bench.genWave == "sine" then
			w = math.sin(ph * 2 * math.pi)
		elseif bench.genWave == "triangle" then
			w = ph < 0.5 and (ph * 4 - 1) or (3 - ph * 4)
		else
			w = ph < 0.5 and 1 or -1
		end
		if bench.genWave == "square" then return bench.genOffset + bench.genAmp * (w > 0 and 1 or 0) end
		return bench.genOffset + bench.genAmp * 0.5 * w
	end
	function gen.stamp(_, ctx)
		if bench.genOn then
			ctx:Source(genP, genN, gen.value(ctx.time), 50)
		else
			ctx:G(genP, genN, OFF_G)
		end
	end
	function gen.commit(_, ctx)
		gen.state = { v = ctx:V(genP) - ctx:V(genN), i = 0, p = 0, on = bench.genOn }
	end
	table.insert(devices, gen)
	-- components
	local alive = {}
	for id, comp in pairs(circuit.comps) do
		alive[id] = true
		local def = Registry.Get(comp.type)
		local builder = def and Builders[def.sim]
		if builder then
			self.persist[id] = self.persist[id] or {}
			local pinNet = nets.pinNet[id]
			local function P(pin)
				local net = pinNet[pin]
				if not net then return 0 end
				return nodeOf[net]
			end
			local dev = builder(comp, P, self.persist[id], self)
			dev.id = id
			dev.comp = comp
			table.insert(devices, dev)
		end
	end
	for id in pairs(self.persist) do
		if not alive[id] then self.persist[id] = nil end
	end
	self.devices = devices
	self.byId = {}
	for _, d in ipairs(devices) do
		self.byId[d.id] = d
	end
	self.dirty = true
end

-- Advance the simulation by dt seconds (one backward-Euler step with non-linear iteration).
function Solver:Step(dt: number)
	local n = self.n
	local ctx = setmetatable({ n = n, dt = dt, time = self.time + dt, x = self.x }, Ctx)
	for _, d in ipairs(self.devices) do
		if d.beginStep then d:beginStep(ctx) end
	end
	local iterations = 0
	local converged = false
	for iter = 1, MAX_ITER do
		iterations = iter
		local A = table.create(n * n, 0)
		local z = table.create(n, 0)
		ctx.A, ctx.z = A, z
		for i = 1, n do
			A[(i - 1) * n + i] = GMIN
		end
		for _, d in ipairs(self.devices) do
			d:stamp(ctx)
		end
		local x, ok = gaussSolve(A, z, n)
		if not ok or not x then break end
		ctx.x = x
		local changed = false
		for _, d in ipairs(self.devices) do
			if d.check and d:check(ctx) then changed = true end
		end
		if not changed then
			converged = true
			break
		end
	end
	self.x = ctx.x
	self.time = ctx.time
	for _, d in ipairs(self.devices) do
		if d.commit then d:commit(ctx) end
	end
	self.converged = converged
	self.stats.iterations = iterations
	self.stats.solves += 1
	self.dirty = false
	return converged
end

----------------------------------------------------------------- queries
function Solver:NodeOfPoint(key: string): number?
	local net = self.nets and self.nets.netOf(key)
	if not net then return nil end
	return self.nodeOf[net]
end

-- Voltage of a point relative to bench ground (PSU -).
function Solver:VoltageAt(key: string): number?
	local node = self:NodeOfPoint(key)
	if node == nil then return nil end
	if node == 0 then return 0 end
	return self.x[node] or 0
end

function Solver:NetVoltage(net: number): number
	local node = self.nodeOf[net]
	if not node or node == 0 then return 0 end
	return self.x[node] or 0
end

function Solver:PinVoltage(compId: string, pin: string): number
	local net = self.nets.pinNet[compId] and self.nets.pinNet[compId][pin]
	if not net then return 0 end
	return self:NetVoltage(net)
end

function Solver:State(id: string)
	local d = self.byId and self.byId[id]
	return d and d.state
end

-- Ohmmeter: inject 1 mA between two points into a de-energised copy of the circuit.
-- Like a real meter, readings are only meaningful with the circuit's power off.
function Solver:MeasureResistance(a: string, b: string): number?
	local probe = Model.Clone(self.circuit)
	probe.bench.psuOn = false
	probe.bench.genOn = false
	for id, c in pairs(probe.comps) do
		local def = Registry.Get(c.type)
		if def.sim == "battery" or def.offboard then Model.RemoveComponent(probe, id) end
	end
	local s = Solver.new()
	-- carry failures over (a burnt resistor reads open)
	for id, p in pairs(self.persist) do
		s.persist[id] = table.clone(p)
	end
	s:SetCircuit(probe)
	local na, nb = s:NodeOfPoint(a), s:NodeOfPoint(b)
	if na == nil or nb == nil then return math.huge end
	if na == nb then return 0 end
	local meter = { id = "OHM" }
	function meter.stamp(_, ctx)
		ctx:I(nb, na, 1e-3)
	end
	table.insert(s.devices, meter)
	s:Step(1) -- dt = 1 s: capacitors look nearly open, inductors nearly short
	local va = na == 0 and 0 or s.x[na]
	local vb = nb == 0 and 0 or s.x[nb]
	local r = (va - vb) / 1e-3
	if r > 2e7 then return math.huge end
	return r
end

-- Find peripheral components whose given pin is on the same net as point `key`.
function Solver:FindPeripheral(key: string, sim: string?, pinName: string?)
	local net = self.nets.netOf(key)
	if not net then return {} end
	local out = {}
	for _, p in ipairs(self.nets.nets[net].pins) do
		local comp = self.circuit.comps[p.comp]
		local def = comp and Registry.Get(comp.type)
		if def and (sim == nil or def.sim == sim) and (pinName == nil or p.pin == pinName) then
			table.insert(out, { comp = comp, def = def, pin = p.pin, dev = self.byId[comp.id] })
		end
	end
	return out
end

-- Electrical diagnostics from the latest solution, combined with static checks.
function Solver:Diagnostics()
	local out = Model.StaticDiagnostics(self.circuit, self.nets)
	for _, d in ipairs(self.devices) do
		local st = d.state
		if st then
			local def = d.comp and Registry.Get(d.comp.type)
			local name = def and def.name or d.id
			if st.failed then table.insert(out, { level = "bad", comp = d.id, text = name .. " " .. st.failed }) end
			if st.text then table.insert(out, { level = "warn", comp = d.id, text = name .. ": " .. st.text }) end
			if st.hot and not st.failed then table.insert(out, { level = "warn", comp = d.id, text = name .. " is running hot" }) end
			if st.reverse then table.insert(out, { level = "info", comp = d.id, text = name .. " is reverse-biased (flip it: long leg/anode toward +)" }) end
			if def and def.sim == "led" and not st.failed and st.i > (d.comp.props.maxCurrent or 0.03) then
				local vs = 5
				table.insert(out, {
					level = "warn",
					comp = d.id,
					text = string.format(
						"%s draws %.0f mA (max %.0f mA). Add a series resistor, e.g. (%.0f V − %.1f V) / 20 mA ≈ %.0f Ω",
						name,
						st.i * 1000,
						d.comp.props.maxCurrent * 1000,
						vs,
						d.comp.props.vf,
						(vs - d.comp.props.vf) / 0.02
					),
				})
			end
			if st.warnings then
				for _, w in ipairs(st.warnings) do
					table.insert(out, { level = "warn", comp = d.id, text = w })
				end
			end
		end
	end
	if not self.converged then
		table.insert(out, { level = "info", text = "Solver hit its iteration limit this step (oscillating feedback?). Results are approximate." })
	end
	return out
end

-- Repair: clears all simulated failures (used by the repair bench / replacing components).
function Solver:ResetFailures(id: string?)
	for cid, p in pairs(self.persist) do
		if id == nil or id == cid then
			p.failed = nil
			p.failedCh = {}
			p.over = 0
		end
	end
end

Solver.Builders = Builders
return Solver
