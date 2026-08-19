--!strict

--[[ PlayerService — sumber kebenaran soal sesi pemain. ]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Framework = require(ReplicatedStorage.Framework)
local Janitor = require(ReplicatedStorage.Packages.Janitor)
local Types = require(ReplicatedStorage.Framework.Types)

export type Session = {
	JoinedAt: number,
	InteractCount: number,
}

local sessions: { [Player]: Session } = {}
local perPlayer: { [Player]: Types.Janitor } = {}

local PlayerService = {
	--[[
		Tiga field ini diisi framework sebelum :OnInit(). Ditulis di sini
		semata-mata supaya tipenya kebaca — nilai yang ditaruh di bawah nggak
		pernah dipakai. Tanpa ini, `self.Log` di dalam method jadi error.
	]]
	Name = "" :: string,
	Janitor = (nil :: any) :: Types.Janitor,
	Log = (nil :: any) :: Types.Logger,

	Client = {
		--[[ Berapa kali pemain ini berhasil interaksi. Client tinggal :Observe(). ]]
		InteractCount = (Framework.Property(0) :: any) :: Types.ServerProperty<number>,
	},
}

--[[
	`self` dianotasi eksplisit di tiap method. Kalau dibiarkan implisit
	(function PlayerService:Foo()), Luau menyimpulkan bentuk `self` dari
	pemakaian, lalu bentrok sendiri dengan tipe Janitor yang generic —
	gejalanya error absurd "Expected 'PlayerService' but got 'PlayerService'".
]]
type Self = typeof(PlayerService)

--[[ Sesi pemain, atau nil kalau dia sudah keluar. ]]
function PlayerService.GetSession(_self: Self, player: Player): Session?
	return sessions[player]
end

--[[ Menaikkan hitungan interaksi dan mereplikasikannya ke pemain itu. ]]
function PlayerService.AddInteract(self: Self, player: Player): number
	local session = sessions[player]
	if session == nil then
		return 0
	end

	session.InteractCount += 1
	self.Client.InteractCount:Set(player, session.InteractCount)

	return session.InteractCount
end

function PlayerService.OnStart(self: Self)
	local function onPlayerAdded(player: Player)
		sessions[player] = { JoinedAt = os.clock(), InteractCount = 0 }

		local janitor = Janitor.new()
		perPlayer[player] = janitor

		-- Ikut mati kalau service dibongkar, tanpa nunggu PlayerRemoving.
		self.Janitor:Add(janitor, "Destroy", player)

		janitor:Add(
			player.CharacterAdded:Connect(function(character: Model)
				self.Log:Info(`{player.Name} spawn di {character:GetPivot().Position}`)
			end),
			"Disconnect"
		)

		self.Log:Info(`{player.Name} masuk`)
	end

	local function onPlayerRemoving(player: Player)
		sessions[player] = nil
		perPlayer[player] = nil
		self.Janitor:Remove(player)
	end

	self.Janitor:Add(Players.PlayerAdded:Connect(onPlayerAdded), "Disconnect")
	self.Janitor:Add(Players.PlayerRemoving:Connect(onPlayerRemoving), "Disconnect")

	for _, player in Players:GetPlayers() do
		onPlayerAdded(player)
	end
end

function PlayerService.OnStop(_self: Self)
	table.clear(sessions)
	table.clear(perPlayer)
end

return Framework.CreateService(PlayerService)
