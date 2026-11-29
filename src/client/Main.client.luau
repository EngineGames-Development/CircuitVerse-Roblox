-- CircuitVerse client bootstrap.
local Players = game:GetService("Players")
local StarterGui = game:GetService("StarterGui")
local player = Players.LocalPlayer

local Controllers = script.Parent:WaitForChild("Controllers")
local UI = script.Parent:WaitForChild("UI")
local State = require(Controllers.State)
local HUD = require(Controllers.HUD)
local BenchClient = require(Controllers.BenchClient)
local Interact = require(Controllers.Interact)
local Audio = require(Controllers.Audio)
local Menus = require(UI.Menus)
local Kit = require(UI.Kit)

local gui = Instance.new("ScreenGui")
gui.Name = "CircuitVerseUI"
gui.ResetOnSpawn = false
gui.IgnoreGuiInset = true
gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
gui.Parent = player:WaitForChild("PlayerGui")

pcall(function()
	StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.Backpack, false)
end)

Kit.Click = function()
	Audio.Play("click")
end
Kit.Hover = function()
	Audio.Play("hover")
end
Kit.Sound = Audio.Play
BenchClient.Sound = Audio.Play

State.Init()
Audio.Init()
HUD.Init(gui)
Menus.Init(gui)
HUD.OpenMenu = Menus.Open
BenchClient.Init()
Interact.Init(gui)
Interact.PlaySound = Audio.Play
