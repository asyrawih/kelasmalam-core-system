--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Framework = require(ReplicatedStorage.Framework)

Framework.Start({ Controllers = script.Controllers }):catch(function(err: any)
	warn(`[Bulungan/Client] Framework.Start() gagal: {err}`)
end)
