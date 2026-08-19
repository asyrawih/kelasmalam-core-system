--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Framework = require(ReplicatedStorage.Framework)

-- Laporan boot dicetak sendiri oleh framework. :catch di sini cuma buat
-- kegagalan Start() itu sendiri (misal folder Services salah), yang kalau
-- dibiarkan bakal tenggelam sebagai unhandled promise rejection.
Framework.Start({ Services = script.Services }):catch(function(err: any)
	warn(`[Bulungan/Server] Framework.Start() gagal: {err}`)
end)
