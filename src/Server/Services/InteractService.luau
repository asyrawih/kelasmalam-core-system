--!strict

--[[
	InteractService — memutuskan interaksi pemain sah atau nggak.

	`Client.Interact` otomatis jadi RPC, `Client.Notify` otomatis jadi
	RemoteSignal. Nggak ada satu pun paket ByteNet yang ditulis tangan di sini.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Constants = require(ReplicatedStorage.Shared.Constants)
local Framework = require(ReplicatedStorage.Framework)
--[[
	Require langsung, bukan lewat ServiceMap: peta itu mengetik service ini juga,
	jadi me-require-nya dari sini bikin siklus di level tipe. Antar-service pakai
	require langsung — sekalian dapat tipe penuh gratis.
]]
local PlayerService = require(script.Parent.PlayerService)
local Types = require(ReplicatedStorage.Framework.Types)

--[[ Jeda minimum antar-interaksi per pemain, dipaksakan di server. ]]
local INTERACT_COOLDOWN = 0.25

--[[ Sejauh apa posisi kiriman client masih dianggap masuk akal. ]]
local MAX_REACH = 12

local lastInteract: { [Player]: number } = {}

local InteractService = {
	Name = "" :: string,
	Janitor = (nil :: any) :: Types.Janitor,
	Log = (nil :: any) :: Types.Logger,

	Client = {
		Notify = (Framework.Signal() :: any) :: Types.ServerSignal<number, string>,
	},
}

type Self = typeof(InteractService)

--[[ Di dalam method Client, `self` adalah tabel Client; service-nya di self.Server. ]]
type ClientSelf = typeof(InteractService.Client) & { Server: Self }

--[[ Dipanggil client: InteractService.Interact(position) -> Promise<boolean> ]]
function InteractService.Client.Interact(self: ClientSelf, player: Player, position: Vector3): boolean
	local service = self.Server

	local now = os.clock()
	local last = lastInteract[player]
	if last ~= nil and now - last < INTERACT_COOLDOWN then
		return false
	end
	lastInteract[player] = now

	local character = player.Character
	if character == nil then
		return false
	end

	-- Payload lewat array referensi, bukan skema byte, jadi bentuknya nggak
	-- dijamin apa-apa. Ini konsekuensi langsung dari memilih auto-RPC.
	if typeof(position) ~= "Vector3" then
		service.Log:Warn(`{player.Name} kirim position yang bukan Vector3`)
		return false
	end

	if (character:GetPivot().Position - position).Magnitude > MAX_REACH then
		service.Log:Warn(`{player.Name} kirim posisi kejauhan, dibuang`)
		return false
	end

	local count = PlayerService:AddInteract(player)
	self.Notify:FireAll(Constants.NOTIFY_KIND.Info, `{player.Name} interaksi ke-{count}`)

	return true
end

function InteractService.OnStop(_self: Self)
	table.clear(lastInteract)
end

return Framework.CreateService(InteractService)
