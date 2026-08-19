--!strict

--[[
    Bulungan Framework — permukaan publik.

    Bentuknya sengaja mirip Knit: service dengan tabel `Client` yang otomatis
    jadi remote, dan akses antar-modul lewat nama (GetService/GetController).
    Bedanya dari Knit, dan ini yang bikin "lebih robust":

      - Satu modul error TIDAK menjatuhkan modul lain. Knit: satu KnitInit gagal
        = seluruh KnitStart semua modul nggak pernah jalan.
      - Error di :OnStart() nggak hilang. Knit menjalankannya lewat task.spawn
        tanpa ditunggu, jadi errornya cuma nge-print lepas.
      - Setiap kegagalan bawa traceback, nama modul, dan fase, lalu dirangkum
        jadi SATU laporan boot.
      - Modul yang mati tetap terdaftar, jadi GetService ke situ bilang "gagal
        di fase Init", bukan "tidak ditemukan".
      - RPC nggak bisa bikin client menggantung: jalur error pun selalu membalas,
        dan ada timeout di sisi client.

    Yang TIDAK kamu dapat, sesuai pilihan desainmu: type-safety. GetService()
    mengembalikan nilai lebar, jadi salah ketik nama method baru ketahuan saat
    runtime. Lihat docs/FRAMEWORK.md bagian "Harga yang dibayar".
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Boot = require(script.Internal.Boot)
local ClientBridge = require(script.Internal.ClientBridge)
local Log = require(script.Internal.Log)
local Promise = require(ReplicatedStorage.Packages.Promise)
local Registry = require(script.Internal.Registry)
local Remote = require(script.Internal.Remote)
local ServerBridge = require(script.Internal.ServerBridge)
local Transport = require(script.Internal.Transport)
local Types = require(script.Types)

export type Service = Types.Service
export type Controller = Types.Controller
export type Janitor = Types.Janitor
export type Promise = Types.Promise
export type Logger = Types.Logger
export type BootReport = Types.BootReport

local IS_SERVER = RunService:IsServer()
local SIDE = if IS_SERVER then "Server" else "Client"

local Framework = {}

local logger = Log.framework(SIDE)

--[[
	Dua flag, bukan satu, karena dua fase ini saling bertolak belakang:
	  - CreateService/CreateController cuma boleh SEBELUM registry dikunci
	    (dipanggil saat Boot.Register me-require file modulnya).
	  - GetService/GetController cuma boleh SESUDAH registry lengkap, dan
	    itu sudah termasuk dari dalam :OnInit() modul lain.
	Makanya `ready` dinyalakan di tengah Start(), bukan di ujungnya.
]]
local startCalled = false
local ready = false
local startedResolve: (() -> ())?
local startedPromise = Promise.new(function(resolve)
	startedResolve = resolve
end)

export type StartConfig = {
	--[[ Folder berisi ModuleScript service. Server saja. ]]
	Services: Instance?,
	--[[ Folder berisi ModuleScript controller. Client saja. ]]
	Controllers: Instance?,
}

--[[
    Mendaftarkan sebuah service (server).

    `def.Client` opsional. Isinya boleh function (jadi RPC), Framework.Signal(),
    atau Framework.Property(default). Di dalam method Client, `self.Server`
    menunjuk balik ke service-nya.
]]
function Framework.CreateService<T>(def: T): T
	assert(not ready, "[Bulungan] CreateService() dipanggil setelah registry dikunci")
	assert(IS_SERVER, "[Bulungan] CreateService() cuma boleh di server — ini file service kekunci di client?")

	local table_ = def :: any
	if table_.Client == nil then
		table_.Client = {}
	end

	Registry.Declare(def, "Service")
	return def
end

--[[ Mendaftarkan sebuah controller (client). ]]
function Framework.CreateController<T>(def: T): T
	assert(not ready, "[Bulungan] CreateController() dipanggil setelah registry dikunci")
	assert(not IS_SERVER, "[Bulungan] CreateController() cuma boleh di client")

	Registry.Declare(def, "Controller")
	return def
end

--[[ Penanda anggota Client yang jadi RemoteSignal. Ditukar objek asli saat Start(). ]]
function Framework.Signal(): any
	return Remote.signalMarker()
end

--[[ Penanda anggota Client yang jadi RemoteProperty per-pemain. ]]
function Framework.Property(default: any): any
	return Remote.propertyMarker(default)
end

--[[
    Mengambil service. Di server: objek service aslinya. Di client: proxy yang
    method-nya mengembalikan Promise.
]]
function Framework.GetService(name: string): any
	assert(
		ready,
		`[Bulungan] GetService("{name}") dipanggil sebelum Framework.Start() — panggil dari :OnInit() ke atas, bukan di body file`
	)

	if IS_SERVER then
		return Registry.Require(name, "Service")
	end

	return ClientBridge.GetService(name)
end

--[[ Mengambil controller. Client saja. ]]
function Framework.GetController(name: string): any
	assert(not IS_SERVER, `[Bulungan] GetController("{name}") nggak ada di server`)
	assert(
		ready,
		`[Bulungan] GetController("{name}") dipanggil sebelum Framework.Start() — panggil dari :OnInit() ke atas, bukan di body file`
	)

	return Registry.Require(name, "Controller")
end

--[[ Promise yang resolve begitu boot selesai. Buat script di luar framework. ]]
function Framework.OnStart(): any
	return startedPromise
end

--[[ Daftar modul + statusnya. Buat panel debug, bukan buat logika game. ]]
function Framework.Inspect(): { Types.BootEntry }
	local list: { Types.BootEntry } = {}

	for _, entry in Registry.All() do
		table.insert(list, { Name = entry.Name, Status = entry.Status, Phase = entry.Phase, Error = entry.Error })
	end

	return list
end

local function startServer(config: StartConfig): Types.BootReport
	local container = config.Services
	assert(container ~= nil, "[Bulungan] Framework.Start() di server butuh field Services")

	Boot.Register(container, "Service", logger)

	-- Tabel Client dijadikan endpoint SEBELUM :OnInit(), supaya service boleh
	-- langsung pakai self.Client.Sesuatu:FireAll() di dalam lifecycle-nya.
	for _, entry in Registry.All() do
		if entry.Status == "Registered" then
			ServerBridge.BindService(entry.Module)
		end
	end

	-- Registry lengkap: mulai sini modul boleh saling GetService().
	ready = true

	Boot.Init(logger)

	-- Manifest cuma memuat service yang lolos Init. Service yang mati sengaja
	-- nggak diekspos, biar client dapat error "nggak ada di manifest" alih-alih
	-- memanggil sesuatu yang separuh hidup.
	local healthy: { Types.Service } = {}
	for _, entry in Registry.All() do
		if entry.Status ~= "Failed" then
			table.insert(healthy, entry.Module)
		end
	end

	Transport.PublishManifest(ServerBridge.BuildManifest(healthy))
	ServerBridge.Listen()

	Boot.Start(logger)
	return Boot.Report(SIDE)
end

local function startClient(config: StartConfig): Types.BootReport
	local container = config.Controllers
	assert(container ~= nil, "[Bulungan] Framework.Start() di client butuh field Controllers")

	-- YIELD sampai server menerbitkan manifest. Aman: fase boot memang boleh
	-- yield, dan inilah yang menghapus footgun "harus require Net duluan".
	local manifest = Transport.AwaitManifest()

	ClientBridge.Build(manifest)
	ClientBridge.Listen()
	ClientBridge.RequestSnapshot()

	Boot.Register(container, "Controller", logger)

	-- Registry lengkap: mulai sini modul boleh saling GetController().
	ready = true

	Boot.Init(logger)
	Boot.Start(logger)

	return Boot.Report(SIDE)
end

--[[
    Menghidupkan framework. Cuma boleh sekali per environment.
    Mengembalikan Promise<BootReport> — nggak wajib di-chain; laporan tetap
    dicetak sendiri.
]]
function Framework.Start(config: StartConfig): any
	assert(not startCalled, "[Bulungan] Framework.Start() sudah pernah dipanggil")
	startCalled = true

	return Promise.new(function(resolve)
		local report = if IS_SERVER then startServer(config) else startClient(config)

		local resolveStarted = startedResolve
		if resolveStarted ~= nil then
			resolveStarted()
		end

		resolve(report)
	end)
end

--[[ Membongkar semuanya. Buat teardown environment, bukan buat restart. ]]
function Framework.Stop(): ()
	assert(startCalled, "[Bulungan] Framework.Stop() dipanggil sebelum Start()")
	Boot.Stop(logger)
end

return Framework
