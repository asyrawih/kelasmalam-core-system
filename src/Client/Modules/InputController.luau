--!strict

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local Core = require(ReplicatedStorage.Core)
local Types = require(ReplicatedStorage.Core.Types)

local InputController = {} :: Types.Module

InputController.Enabled = true

function InputController:Init()
	print("test")
end

function InputController:Start()
	-- Aman dipanggil di :Start() — semua modul sudah lewat Core.Load().
	local network = Core.Get("NetworkController")
	local player = Players.LocalPlayer

	self.Janitor:Add(
		UserInputService.InputBegan:Connect(function(input: InputObject, processed: boolean)
			if processed or not self.Enabled then
				return
			end

			if input.KeyCode == Enum.KeyCode.F then
				local character = player.Character
				if character == nil then
					return
				end

				-- Posisi ini cuma petunjuk buat server, bukan sumber kebenaran.
				-- Server yang memutuskan interaksinya sah atau nggak.
				network:Interact(character:GetPivot().Position)
			end
		end),
		"Disconnect"
	)
end

return InputController
