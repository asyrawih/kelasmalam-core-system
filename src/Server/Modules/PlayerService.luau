--!strict

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Janitor = require(ReplicatedStorage.Packages.Janitor)
local Types = require(ReplicatedStorage.Core.Types)

local PlayerService = {} :: Types.Module

-- Janitor per pemain: umurnya lebih pendek dari modul, jadi punya wadah sendiri.
local perPlayer: { [Player]: Types.Janitor } = {}

function PlayerService:Init()
	table.clear(perPlayer)
end

function PlayerService:Start()
	local function onPlayerAdded(player: Player)
		local janitor = Janitor.new()
		perPlayer[player] = janitor

		-- Ikut mati kalau modul dibongkar, tanpa nunggu PlayerRemoving.
		self.Janitor:Add(janitor, "Destroy", player)

		janitor:Add(
			player.CharacterAdded:Connect(function(character)
				print(`[PlayerService] {player.Name} spawn di {character:GetPivot().Position}`)
			end),
			"Disconnect"
		)

		print(`[PlayerService] {player.Name} masuk`)
	end

	local function onPlayerRemoving(player: Player)
		perPlayer[player] = nil
		-- Remove memanggil :Destroy() janitor-nya sekalian melepas dari self.Janitor.
		self.Janitor:Remove(player)
	end

	self.Janitor:Add(Players.PlayerAdded:Connect(onPlayerAdded), "Disconnect")
	self.Janitor:Add(Players.PlayerRemoving:Connect(onPlayerRemoving), "Disconnect")

	for _, player in Players:GetPlayers() do
		onPlayerAdded(player)
	end
end

function PlayerService:Destroy()
	-- Connection & janitor per-pemain sudah diurus self.Janitor oleh Core.
	-- Sisakan method ini untuk state yang bukan milik Janitor.
	table.clear(perPlayer)
end

return PlayerService
