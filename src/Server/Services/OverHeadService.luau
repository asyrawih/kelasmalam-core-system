local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Framework = require(ReplicatedStorage.Framework)
local Types = require(ReplicatedStorage.Framework.Types)

local OverHeadService = {
	Name = "OverHeadService" :: string,
	Janitor = (nil :: any) :: Types.Janitor,
	Log = (nil :: any) :: Types.Logger,
} :: Types.Service

type Self = typeof(OverHeadService)

function OverHeadService.OnInit(self: Self)
	self.Log:Info("Cek Cek Service")
end

function OverHeadService.OnStart(self: Self)
	self.Log:Error("test")
end

return Framework.CreateService(OverHeadService)
