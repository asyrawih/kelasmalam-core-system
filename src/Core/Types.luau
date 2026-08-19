--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local JanitorModule = require(ReplicatedStorage.Packages.Janitor)

-- Re-export lewat typeof: file re-export Wally (`return require(...)`) tidak
-- meneruskan `export type`, jadi tipenya diambil dari nilai konstruktornya.
export type Janitor = typeof(JanitorModule.new())

--[[
	Kontrak sebuah modul Core.

	Semua method lifecycle opsional. `Name` dan `Janitor` diisi otomatis oleh
	Core sebelum :Init() jalan — jangan diisi manual.
]]
export type Module = {
	Name: string,
	Janitor: Janitor,

	Init: ((self: Module) -> ())?,
	Start: ((self: Module) -> ())?,
	Destroy: ((self: Module) -> ())?,

	[any]: any,
}

return {}
