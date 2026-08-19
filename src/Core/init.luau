--!strict

--[[
	Core — titik awal semua script.

	Alur:
		1. Loader (Server/Client) memanggil Core.Load(container) untuk mendaftarkan modul.
		2. Core.Start() menjalankan lifecycle:
			- Core mengisi `module.Name` dan `module.Janitor` (Janitor baru per modul).
			- :Init()    — sinkron, urut nama. JANGAN yield di sini.
			- :Start()   — dijalankan di thread terpisah. Boleh yield.
		3. Core.Destroy() membongkar semuanya dengan urutan terbalik:
			- :Destroy() modul dipanggil dulu (kalau ada),
			- lalu module.Janitor:Destroy() membersihkan sisanya.

	Aturan pakai Janitor:
		Apa pun yang lu bikin di :Init()/:Start() dan punya umur sepanjang modul
		— connection, Instance, thread, tween — masukin ke self.Janitor.
		Yang umurnya lebih pendek (misal per-round, per-player) pakai Janitor
		sendiri yang di-Add ke self.Janitor supaya ikut kebersihan induknya.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Janitor = require(ReplicatedStorage.Packages.Janitor)
local Types = require(script.Types)

export type Module = Types.Module
export type Janitor = Types.Janitor

-- Diikat ke alias tipe di Types supaya setiap `module.Janitor` punya tipe yang
-- sama persis, bukan hasil instansiasi generic yang beda per lokasi pemanggilan.
local newJanitor: () -> Types.Janitor = Janitor.new

--[[ pcall bertipe: Luau mengikat nilai kedua ke tipe return fn, yang di sini kosong. ]]
local function safeCall(fn: (Module) -> (), module: Module): (boolean, string?)
	return (pcall :: any)(fn, module)
end

local Core = {}

local modules: { [string]: Module } = {}
local order: { Module } = {}
local started = false
local destroyed = false

--[[
	Mendaftarkan semua ModuleScript yang jadi anak langsung dari `container`.
	ModuleScript bersarang sengaja diabaikan — anggap itu helper privat.
]]
function Core.Load(container: Instance): ()
	assert(not started, "[Core] Core.Load() dipanggil setelah Core.Start()")

	local children = container:GetChildren()
	table.sort(children, function(a, b)
		return a.Name < b.Name
	end)

	for _, child in children do
		if not child:IsA("ModuleScript") then
			continue
		end

		local name = child.Name
		assert(modules[name] == nil, `[Core] Modul duplikat: "{name}"`)

		local ok, result = pcall(require, child)
		assert(ok, `[Core] Gagal require "{name}": {result}`)
		assert(type(result) == "table", `[Core] Modul "{name}" harus mengembalikan table`)

		local module = result :: Module
		module.Name = name
		module.Janitor = newJanitor()

		modules[name] = module
		table.insert(order, module)
	end
end

--[[ Mengambil modul yang sudah didaftarkan. Aman dipanggil dari :Init() ke atas. ]]
function Core.Get(name: string): Module
	local module = modules[name]
	assert(module, `[Core] Modul "{name}" tidak ditemukan`)
	return module
end

--[[ Menjalankan lifecycle. Hanya boleh dipanggil sekali per environment. ]]
function Core.Start(): ()
	assert(not started, "[Core] Core.Start() sudah pernah dipanggil")
	started = true

	for _, module in order do
		local init = module.Init :: ((self: any) -> ())?
		if init then
			init(module)
		end
	end

	for _, module in order do
		local start = module.Start :: ((self: any) -> ())?
		if start then
			task.spawn(start, module)
		end
	end
end

--[[
	Membongkar semua modul dengan urutan terbalik dari Start.
	Setelah ini Core tidak bisa dipakai lagi — untuk teardown environment,
	bukan untuk restart.
]]
function Core.Destroy(): ()
	assert(started, "[Core] Core.Destroy() dipanggil sebelum Core.Start()")
	assert(not destroyed, "[Core] Core.Destroy() sudah pernah dipanggil")
	destroyed = true

	for index = #order, 1, -1 do
		local module = order[index]

		local destroy = module.Destroy :: ((self: any) -> ())?
		if destroy then
			local ok, err = safeCall(destroy, module)
			if not ok then
				warn(`[Core] Error di {module.Name}:Destroy() — {err}`)
			end
		end

		module.Janitor:Destroy()
	end

	table.clear(modules)
	table.clear(order)
end

return Core
