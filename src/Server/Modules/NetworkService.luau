--!strict

--[[
    NetworkService — pintu masuk & keluar paket di sisi server.

    Modul server lain nggak perlu kenal ByteNet: mereka manggil
    Core.Get("NetworkService"):Notify(...) / :Broadcast(...), dan paket yang
    masuk diterjemahkan di sini jadi aksi.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Constants = require(ReplicatedStorage.Shared.Constants)
local Net = require(ReplicatedStorage.Shared.Net)
local Types = require(ReplicatedStorage.Core.Types)

local NetworkService = {} :: Types.Module

-- Jeda minimum antar-Interact per pemain. Client bisa dioprek, jadi apa pun
-- yang datang dari sana dianggap belum dipercaya sampai dicek di sini.
local INTERACT_COOLDOWN = 0.25

local lastInteract: { [Player]: number } = {}

--[[
    ByteNet 0.4.x nggak punya API buat melepas listener — listen() cuma push ke
    array internal. Jadi listener didaftarkan sekali di :Init() dan dimatikan
    lewat flag ini pas :Destroy(), bukan lewat Janitor seperti connection biasa.
]]
local listening = false

--[[ Kirim notifikasi ke satu pemain. ]]
function NetworkService:Notify(player: Player, kind: number, message: string)
	Net.Notify.sendTo({ kind = kind, message = message }, player)
end

--[[ Kirim notifikasi ke semua pemain. ]]
function NetworkService:Broadcast(kind: number, message: string)
	Net.Notify.sendToAll({ kind = kind, message = message })
end

function NetworkService:Init()
	table.clear(lastInteract)
	listening = true

	-- Callback jalan di thread daur-ulang milik ByteNet: jangan yield di sini.
	-- Kalau butuh kerja panjang, lempar ke task.spawn/task.defer.
	Net.Interact.listen(function(data, player)
		-- `player` cuma nil kalau listener ini jalan di client.
		if not listening or player == nil then
			return
		end

		local now = os.clock()
		local last = lastInteract[player]
		if last ~= nil and now - last < INTERACT_COOLDOWN then
			return
		end
		lastInteract[player] = now

		print(`[NetworkService] {player.Name} interaksi di {data.position}`)

		Net.Notify.sendToAll({
			kind = Constants.NOTIFY_KIND.Info,
			message = `{player.Name} menekan interaksi`,
		})
	end)
end

function NetworkService:Start()
	self.Janitor:Add(
		Players.PlayerRemoving:Connect(function(player: Player)
			lastInteract[player] = nil
		end),
		"Disconnect"
	)
end

function NetworkService:Destroy()
	-- Listener ByteNet nggak bisa dilepas, jadi dilumpuhkan lewat flag.
	listening = false
	table.clear(lastInteract)
end

return NetworkService
