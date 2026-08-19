--!strict

--[[ Sample — kerangka controller kosong buat dicontek. ]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Framework = require(ReplicatedStorage.Framework)
local Types = require(ReplicatedStorage.Framework.Types)

local Sample = {
	Name = "" :: string,
	Janitor = (nil :: any) :: Types.Janitor,
	Log = (nil :: any) :: Types.Logger,
}

type Self = typeof(Sample)

function Sample.OnInit(self: Self)
	self.Log:Info("init")
end

function Sample.OnStart(self: Self)
	self.Log:Info("start")
end

return Framework.CreateController(Sample)
