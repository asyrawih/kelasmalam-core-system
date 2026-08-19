--!strict

--[[
    Tipe bersama seluruh framework.

    Catatan soal type-safety: kamu memilih akses antar-modul lewat registry
    string (Framework.GetService("Shop")), jadi Service/Controller sengaja punya
    `[any]: any`. Konsekuensinya salah ketik nama method baru ketahuan saat
    runtime. Itu keputusan sadar, bukan kelalaian — lihat docs/FRAMEWORK.md.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local JanitorModule = require(ReplicatedStorage.Packages.Janitor)
local PromiseModule = require(ReplicatedStorage.Packages.Promise)

-- Re-export lewat typeof: file re-export Wally (`return require(...)`) tidak
-- meneruskan `export type`, jadi tipenya diambil dari nilai konstruktornya.
export type Janitor = typeof(JanitorModule.new())
export type Promise = typeof(PromiseModule.new(function() end))

--[[ Apa pun yang bisa dilepas dan dimasukkan ke Janitor dengan "Disconnect". ]]
export type Connection = {
	Disconnect: (self: Connection) -> (),
}

--[[ RemoteSignal dilihat dari sisi client. ]]
export type ClientSignal<T...> = {
	Connect: (self: ClientSignal<T...>, handler: (T...) -> ()) -> Connection,
	Fire: (self: ClientSignal<T...>, T...) -> (),
}

--[[ RemoteSignal dilihat dari sisi server. Handler-nya selalu dapat player dulu. ]]
export type ServerSignal<T...> = {
	Connect: (self: ServerSignal<T...>, handler: (player: Player, T...) -> ()) -> Connection,
	FireTo: (self: ServerSignal<T...>, player: Player, T...) -> (),
	FireAll: (self: ServerSignal<T...>, T...) -> (),
	FireExcept: (self: ServerSignal<T...>, except: Player, T...) -> (),
}

--[[ RemoteProperty dilihat dari sisi client. Read-only. ]]
export type ClientProperty<T> = {
	Get: (self: ClientProperty<T>) -> T,
	IsReady: (self: ClientProperty<T>) -> boolean,
	Observe: (self: ClientProperty<T>, handler: (value: T) -> ()) -> Connection,
}

--[[ RemoteProperty dilihat dari sisi server. ]]
export type ServerProperty<T> = {
	Get: (self: ServerProperty<T>, player: Player) -> T,
	Set: (self: ServerProperty<T>, player: Player, value: T) -> (),
	SetAll: (self: ServerProperty<T>, value: T) -> (),
}

--[[ Logger per modul. Prefix-nya sudah berisi nama modulnya. ]]
export type Logger = {
	Info: (self: Logger, message: string) -> (),
	Warn: (self: Logger, message: string) -> (),
	Error: (self: Logger, message: string) -> (),
}

--[[
    Status sebuah modul di dalam registry.

    `Failed` berarti modul itu error di Init atau Start dan sudah dimatikan,
    TAPI modul lain tetap jalan (kamu memilih isolasi penuh). Modul yang Failed
    tetap ada di registry supaya GetService() bisa ngasih pesan yang jelas
    alih-alih "tidak ditemukan".
]]
export type Status = "Registered" | "Initialized" | "Started" | "Failed" | "Stopped"

--[[
    Apa yang framework isikan otomatis ke tabel modulmu sebelum :OnInit() jalan.
    Jangan diisi manual.
]]
export type Injected = {
	Name: string,
	Janitor: Janitor,
	Log: Logger,
}

export type Lifecycle = {
	OnInit: ((self: any) -> ())?,
	OnStart: ((self: any) -> ())?,
	OnStop: ((self: any) -> ())?,
}

--[[
    Service — modul sisi server.

    `Client` adalah tabel yang diekspos ke client. Isinya boleh:
      - function  -> jadi RPC (client memanggilnya, dapat Promise)
      - Signal    -> Framework.Signal(), server->client dan client->server
      - Property  -> Framework.Property(default), state per-pemain
    Di dalam method Client, `self.Server` menunjuk ke service-nya sendiri.
]]
export type Service = Injected & Lifecycle & {
	Client: { [string]: any },
	[any]: any,
}

--[[ Controller — modul sisi client. Tidak punya tabel Client. ]]
export type Controller = Injected & Lifecycle & {
	[any]: any,
}

--[[ Hasil satu fase boot untuk satu modul, dipakai laporan agregat. ]]
export type BootEntry = {
	Name: string,
	Status: Status,
	Phase: string?,
	Error: string?,
}

export type BootReport = {
	Ok: boolean,
	Entries: { BootEntry },
	FailedCount: number,
}

return {}
