--!strict

--[[
    NetworkController — pintu masuk & keluar paket di sisi client.

    Controller lain nggak perlu kenal ByteNet: mereka manggil
    Core.Get("NetworkController"):Interact(...), dan paket dari server
    diterjemahkan di sini jadi aksi lokal (UI, sound, efek).
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Constants = require(ReplicatedStorage.Shared.Constants)
local Net = require(ReplicatedStorage.Shared.Net)
local Types = require(ReplicatedStorage.Core.Types)

local NetworkController = {} :: Types.Module

local KIND_LABEL: { [number]: string } = {
	[Constants.NOTIFY_KIND.Info] = "INFO",
	[Constants.NOTIFY_KIND.Warning] = "WARN",
	[Constants.NOTIFY_KIND.Error] = "ERROR",
}

-- Sama seperti di NetworkService: listener ByteNet nggak bisa dilepas,
-- jadi dimatikan lewat flag pas :Destroy().
local listening = false

--[[ Satu-satunya jalan keluar paket Interact dari client. ]]
function NetworkController:Interact(position: Vector3)
	Net.Interact.send({ position = position })
end

function NetworkController:Init()
	listening = true

	-- Jangan yield di dalam callback (thread-nya didaur ulang ByteNet).
	Net.Notify.listen(function(data)
		if not listening then
			return
		end

		-- Server bisa saja lebih baru dari client dan kirim kind yang belum
		-- dikenal — perlakukan sebagai Info, jangan error.
		local label = KIND_LABEL[data.kind] or "INFO"
		print(`[Notify/{label}] {data.message}`)
	end)
end

function NetworkController:Destroy()
	listening = false
end

return NetworkController
