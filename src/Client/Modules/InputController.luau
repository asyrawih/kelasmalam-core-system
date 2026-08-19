--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local Types = require(ReplicatedStorage.Core.Types)

local InputController = {} :: Types.Module

InputController.Enabled = true

function InputController:Init() 
	print("test")
end

function InputController:Start()
	self.Janitor:Add(
		UserInputService.InputBegan:Connect(function(input: InputObject, processed: boolean)
			if processed or not self.Enabled then
				return
			end

			if input.KeyCode == Enum.KeyCode.F then
				print("[InputController] F ditekan")
			end
		end),
		"Disconnect"
	)
end

return InputController
