return function(OW)
	local AssetKit = require(OW.Shared.AssetKit)
	local Registry = require(OW.Shared.ComponentRegistry)

	local function block(size: Vector3, cf: CFrame?): Part
		local p = Instance.new("Part")
		p.Size = size
		p.CFrame = cf or CFrame.new(50, 20, -30)
		return p
	end

	return {
		["component mapping covers kit parts, keeps resistors procedural"] = function(t)
			t.eq(AssetKit.ComponentName(Registry.Get("led_red")), "LED", "red LED")
			t.eq(AssetKit.ComponentName(Registry.Get("timer_555")), "ChipDIP14", "555")
			t.eq(AssetKit.ComponentName(Registry.Get("ic_7404")), "ChipDIP14", "7404")
			t.eq(AssetKit.ComponentName(Registry.Get("capacitor_elec")), "CapacitorElectrolytic", "electrolytic")
			t.eq(AssetKit.ComponentName(Registry.Get("button")), "TactileButton", "button")
			t.eq(AssetKit.ComponentName(Registry.Get("resistor")), nil, "resistor stays procedural")
			t.eq(AssetKit.Template(nil), nil, "nil name")
		end,
		["fit scales the long axis to the requested length on the surface"] = function(t)
			local frame = CFrame.new(1, 2, 3)
			local fitted = AssetKit.Fit(block(Vector3.new(4, 1, 2)), frame, 2) :: Part
			t.near(fitted.Size.X, 2, 1e-4, "length")
			t.near(fitted.Size.Y, 0.5, 1e-4, "uniform scale")
			t.near(fitted.Position.Y - fitted.Size.Y / 2, 2, 1e-4, "base on surface")
			t.near((fitted.Position - Vector3.new(1, 2.25, 3)).Magnitude, 0, 1e-4, "centred")
			t.ok(fitted.Anchored and not fitted.CanCollide, "anchored, no collision")
		end,
		["fit turns a Z-long template onto the frame X axis"] = function(t)
			local frame = CFrame.new(0, 0, 0) * CFrame.Angles(0, math.rad(30), 0)
			local fitted = AssetKit.Fit(block(Vector3.new(1, 1, 5)), frame, 2.5) :: Part
			-- the 5-stud axis (now 2.5) must lie along the frame's X direction
			local long = fitted.CFrame:VectorToWorldSpace(Vector3.zAxis)
			t.near(math.abs(long:Dot(frame.XVector)), 1, 1e-4, "aligned with frame X")
			t.near(fitted.Size.Z, 2.5, 1e-4, "length")
		end,
		["kit colour table covers every asset"] = function(t)
			local KitColors = require(OW.Shared.KitColors)
			for _, name in ipairs(AssetKit.Names) do
				local entries = KitColors[name]
				t.ok(entries ~= nil and #entries > 0, name .. " has colours")
				for _, e in ipairs(entries or {}) do
					t.ok((Enum.Material :: any)[e[4]] ~= nil, name .. " material " .. tostring(e[4]))
				end
			end
		end,
		["tint leaves metal parts alone"] = function(t)
			local m = Instance.new("Model")
			local glass = block(Vector3.one)
			glass.Material = Enum.Material.SmoothPlastic
			glass.Parent = m
			local leg = block(Vector3.one)
			leg.Material = Enum.Material.Metal
			leg.Color = Color3.fromRGB(128, 128, 128)
			leg.Parent = m
			AssetKit.Tint(m, Color3.new(1, 0, 0))
			t.eq(glass.Color, Color3.new(1, 0, 0), "glass tinted")
			t.eq(leg.Color, Color3.fromRGB(128, 128, 128), "leg untouched")
		end,
		["fit works on models and lifts them"] = function(t)
			local m = Instance.new("Model")
			local a = block(Vector3.new(2, 1, 1), CFrame.new(10, 5, 0))
			a.Parent = m
			local b = block(Vector3.new(2, 1, 1), CFrame.new(12, 5, 0))
			b.Parent = m
			m.PrimaryPart = a
			local fitted = AssetKit.Fit(m, CFrame.new(0, 1, 0), 2, 0.5) :: Model
			local cf, size = fitted:GetBoundingBox()
			t.near(size.X, 2, 1e-3, "length")
			t.near(cf.Position.Y - size.Y / 2, 1.5, 1e-3, "lifted base")
			t.near(cf.Position.X, 0, 1e-3, "centred")
		end,
	}
end
