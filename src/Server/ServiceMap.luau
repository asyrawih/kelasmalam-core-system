--!strict

--[[
	Peta service bertipe untuk kode server.

	Ini jawaban atas "gimana caranya tau service yang tersedia apa aja".
	`Services.` di editor bakal melistkan semuanya, dan tiap entri bertipe
	persis seperti modulnya — salah nama method atau salah argumen ketahuan
	waktu analyze, bukan waktu main.

		local Services = require(ServerScriptService.Server.ServiceMap)
		Services.PlayerService:AddInteract(player)

	Tipenya diambil lewat `typeof(require(...))`, yang DIHAPUS saat compile —
	nggak ada require runtime ke modul service dari sini, jadi nggak ada siklus.
	Resolusi aslinya lazy lewat __index.

	Kalau nambah service baru, tambahkan satu baris di Map. Lupa nambah cuma
	bikin autocomplete-nya nggak muncul; runtime-nya tetap jalan. Sebaliknya,
	kalau file service dihapus tapi barisnya ketinggalan, analyze langsung gagal.

	CATATAN: file ini sengaja di luar folder Services/ supaya nggak ikut
	terdaftar sebagai service.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local Framework = require(ReplicatedStorage.Framework)

export type Map = {
	PlayerService: typeof(require(ServerScriptService.Server.Services.PlayerService)),
	InteractService: typeof(require(ServerScriptService.Server.Services.InteractService)),
}

return (
	setmetatable({}, {
		__index = function(_self, name: string)
			return Framework.GetService(name)
		end,
	}) :: any
) :: Map
