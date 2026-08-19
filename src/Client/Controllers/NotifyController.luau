--!strict

--[[ NotifyController — menampilkan apa pun yang dikirim server. ]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Constants = require(ReplicatedStorage.Shared.Constants)
local Framework = require(ReplicatedStorage.Framework)
local Services = require(script.Parent.Parent.ServiceMap)
local Types = require(ReplicatedStorage.Framework.Types)

local NotifyController = {
	Name = "" :: string,
	Janitor = (nil :: any) :: Types.Janitor,
	Log = (nil :: any) :: Types.Logger,
}

type Self = typeof(NotifyController)

local KIND_LABEL: { [number]: string } = {
	[Constants.NOTIFY_KIND.Info] = "INFO",
	[Constants.NOTIFY_KIND.Warning] = "WARN",
	[Constants.NOTIFY_KIND.Error] = "ERROR",
}

function NotifyController.OnStart(self: Self)
	-- RemoteSignal: dilepas lewat Janitor seperti connection biasa.
	self.Janitor:Add(
		Services.InteractService.Notify:Connect(function(kind: number, message: string)
			-- Server bisa saja lebih baru dan mengirim kind yang belum dikenal
			-- client — perlakukan sebagai Info, jangan error.
			local label = KIND_LABEL[kind] or "INFO"
			print(`[Notify/{label}] {message}`)
		end),
		"Disconnect"
	)

	-- RemoteProperty: handler dipanggil begitu nilai pertama dari server sampai,
	-- lalu tiap kali berubah.
	self.Janitor:Add(
		Services.PlayerService.InteractCount:Observe(function(count: number)
			self.Log:Info(`hitungan interaksi kamu: {count}`)
		end),
		"Disconnect"
	)
end

return Framework.CreateController(NotifyController)
