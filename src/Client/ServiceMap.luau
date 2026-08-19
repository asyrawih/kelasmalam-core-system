--!strict

--[[
	Peta service bertipe untuk kode client.

		local Services = require(StarterPlayer.StarterPlayerScripts.Client.ServiceMap)
		Services.InteractService.Interact(position):andThen(print)

	Tipenya dari Shared/ClientApi, bukan dari modul service-nya — bentuk di
	client memang beda (method jadi Promise). Alasannya ditulis di file itu.

	CATATAN: file ini sengaja di luar folder Controllers/ supaya nggak ikut
	terdaftar sebagai controller.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local ClientApi = require(ReplicatedStorage.Shared.ClientApi)
local Framework = require(ReplicatedStorage.Framework)

export type Map = {
	InteractService: ClientApi.InteractService,
	PlayerService: ClientApi.PlayerService,
}

return (
	setmetatable({}, {
		__index = function(_self, name: string)
			return Framework.GetService(name)
		end,
	}) :: any
) :: Map
