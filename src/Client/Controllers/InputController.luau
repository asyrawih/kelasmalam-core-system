--!strict

--[[ InputController — menerjemahkan input jadi panggilan ke service. ]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local Framework = require(ReplicatedStorage.Framework)
local Services = require(script.Parent.Parent.ServiceMap)
local Types = require(ReplicatedStorage.Framework.Types)

local InputController = {
	-- Diisi framework sebelum :OnInit(). Ditulis biar tipenya kebaca.
	Name = "" :: string,
	Janitor = (nil :: any) :: Types.Janitor,
	Log = (nil :: any) :: Types.Logger,
}

type Self = typeof(InputController)

local enabled = true

--[[ Dipakai UI buat mematikan input pas menu kebuka. ]]
function InputController.SetEnabled(_self: Self, value: boolean)
	enabled = value
end

function InputController.OnStart(self: Self)
	local player = Players.LocalPlayer

	self.Janitor:Add(
		UserInputService.InputBegan:Connect(function(input: InputObject, processed: boolean)
			if processed or not enabled or input.KeyCode ~= Enum.KeyCode.F then
				return
			end

			local character = player.Character
			if character == nil then
				return
			end

			-- Method service di client mengembalikan Promise. Posisi ini cuma
			-- petunjuk; server yang memutuskan sah atau nggak.
			Services.InteractService
				.Interact(character:GetPivot().Position)
				:andThen(function(granted: boolean)
					if not granted then
						self.Log:Info("interaksi ditolak server")
					end
				end)
				:catch(function(err: any)
					self.Log:Warn(`Interact gagal: {err}`)
				end)
		end),
		"Disconnect"
	)
end

return Framework.CreateController(InputController)
