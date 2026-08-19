# Bulungan Framework — Panduan Lengkap

Framework service/controller untuk project ini. Pengganti `src/Core` yang lama.

Bentuknya mirip **Knit**: service punya tabel `Client` yang otomatis jadi remote,
dan modul saling akses lewat nama. Knit sendiri sudah diarsipkan sejak Juli 2024
karena string-lookup + remote dinamis bikin type-safety mustahil — framework ini
mengambil ergonominya, lalu menambal bagian yang memang bisa ditambal:
type-safety dikembalikan lewat **ServiceMap**, dan kegagalan satu modul tidak
lagi menjatuhkan modul lain.

---

## Daftar isi

1. [Peta file](#1-peta-file)
2. [Menyalakan framework](#2-menyalakan-framework)
3. [Service pertama](#3-service-pertama)
4. [Controller pertama](#4-controller-pertama)
5. [Lifecycle](#5-lifecycle)
6. [Janitor](#6-janitor)
7. [Akses antar modul](#7-akses-antar-modul)
8. [Networking](#8-networking)
9. [Checklist nambah service](#9-checklist-nambah-service)
10. [Debugging](#10-debugging)
11. [Batas keras & jebakan](#11-batas-keras--jebakan)
12. [Referensi API](#12-referensi-api)
13. [Resep](#13-resep)

---

## 1. Peta file

| Path | Isi |
|---|---|
| `src/Framework/init.luau` | Permukaan publik. Ini satu-satunya yang perlu di-require. |
| `src/Framework/Types.luau` | Semua tipe. |
| `src/Framework/Internal/` | Isi perut. Jangan di-require dari luar framework. |
| `src/Server/Services/` | Modul server. **Nama service = nama file.** |
| `src/Server/ServiceMap.luau` | Peta bertipe untuk kode server. |
| `src/Client/Controllers/` | Modul client. |
| `src/Client/ServiceMap.luau` | Peta bertipe untuk kode client. |
| `src/Shared/ClientApi.luau` | Kontrak service dilihat dari client. |

`ServiceMap.luau` sengaja ditaruh di luar folder `Services/` dan `Controllers/`
supaya tidak ikut terdaftar sebagai modul.

---

## 2. Menyalakan framework

Sudah terpasang, jadi ini cuma buat tahu apa yang terjadi.

```lua
-- src/Server/init.server.luau
local Framework = require(ReplicatedStorage.Framework)

Framework.Start({ Services = script.Services }):catch(function(err: any)
	warn(`[Bulungan/Server] Framework.Start() gagal: {err}`)
end)
```

```lua
-- src/Client/init.client.luau
Framework.Start({ Controllers = script.Controllers }):catch(function(err: any)
	warn(`[Bulungan/Client] Framework.Start() gagal: {err}`)
end)
```

`Framework.Start()` mengembalikan `Promise<BootReport>`. Tidak wajib di-chain —
laporan boot tetap dicetak sendiri. `:catch` di atas cuma untuk kegagalan
`Start()` itu sendiri (misal folder salah), yang kalau dibiarkan akan tenggelam
sebagai unhandled rejection.

Script di luar framework yang mau menunggu boot selesai:

```lua
Framework.OnStart():andThen(function()
	-- semua modul sudah :OnStart()
end)
```

---

## 3. Service pertama

Buat file di `src/Server/Services/`. Nama file jadi nama service — **tidak ada
field `Name`** yang perlu diisi.

```lua
--!strict

--[[ ShopService — jual beli item. ]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Framework = require(ReplicatedStorage.Framework)
local Types = require(ReplicatedStorage.Framework.Types)

local CATALOG: { [number]: string } = {
	[1] = "Topi Bambu",
	[2] = "Sarung Tangan",
}

local ShopService = {
	--[[
		Tiga field ini diisi framework sebelum :OnInit(). Ditulis di sini
		semata-mata supaya tipenya kebaca — nilai di bawah tidak pernah dipakai.
		Tanpa ini, `self.Log` di dalam method jadi error.
	]]
	Name = "" :: string,
	Janitor = (nil :: any) :: Types.Janitor,
	Log = (nil :: any) :: Types.Logger,

	--[[ Apa pun di sini otomatis jadi endpoint jaringan. Lihat bab 8. ]]
	Client = {
		Stock = (Framework.Property(0) :: any) :: Types.ServerProperty<number>,
	},
}

--[[
	`self` dianotasi eksplisit di tiap method — jangan `function ShopService:Foo()`.
	Kalau dibiarkan implisit, Luau menyimpulkan bentuk `self` dari pemakaian lalu
	bentrok sendiri dengan tipe Janitor yang generic, dan errornya membingungkan:
	"Expected 'ShopService' but got 'ShopService'".
]]
type Self = typeof(ShopService)

--[[ Cuma server. Client tidak bisa memanggil ini. ]]
function ShopService.Grant(self: Self, player: Player, itemId: number): boolean
	if CATALOG[itemId] == nil then
		return false
	end

	self.Log:Info(`{player.Name} dapat {CATALOG[itemId]}`)
	return true
end

function ShopService.OnStart(self: Self)
	self.Log:Info("siap")
end

return Framework.CreateService(ShopService)
```

Terakhir daftarkan di `src/Server/ServiceMap.luau` (bab 9).

---

## 4. Controller pertama

Sama, tanpa tabel `Client`. Taruh di `src/Client/Controllers/`.

```lua
--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Framework = require(ReplicatedStorage.Framework)
local Services = require(script.Parent.Parent.ServiceMap)
local Types = require(ReplicatedStorage.Framework.Types)

local ShopController = {
	Name = "" :: string,
	Janitor = (nil :: any) :: Types.Janitor,
	Log = (nil :: any) :: Types.Logger,
}

type Self = typeof(ShopController)

function ShopController.OnStart(self: Self)
	self.Janitor:Add(
		Services.ShopService.Stock:Observe(function(stock: number)
			self.Log:Info(`stok sekarang {stock}`)
		end),
		"Disconnect"
	)
end

return Framework.CreateController(ShopController)
```

---

## 5. Lifecycle

| Fase | Boleh yield | Jalannya |
|---|---|---|
| `OnInit` | ya | Berurutan menurut nama file. |
| `OnStart` | ya | Tiap modul di thread sendiri, tidak ditunggu. |
| `OnStop` | ya | Urutan terbalik, lalu `self.Janitor:Destroy()`. |

Semua opsional — modul tanpa lifecycle sama sekali tetap sah.

**Kontraknya:**

- Selesai `:OnInit()`, API modulmu harus sudah siap dipakai modul lain.
- `:OnStart()` tempat mulai bicara ke modul lain dan memasang connection.
- Body file (di luar method) hanya boleh mendeklarasikan. Jangan menyentuh
  Workspace, jangan `:Connect`, jangan memanggil service lain.

**`OnInit` boleh yield.** Ini beda dari `Core` lama yang melarangnya, dan itulah
yang menghapus footgun "harus require Net dulu di entrypoint".

`Framework.Stop()` membongkar semuanya (urutan terbalik, `OnStop` lalu Janitor).
Untuk teardown environment, bukan untuk restart — framework tidak bisa dinyalakan
ulang setelah itu.

---

## 6. Janitor

`self.Janitor` sudah disiapkan framework, satu per modul, dan otomatis
`:Destroy()` saat `OnStop` atau saat modul itu gagal.

Aturannya: **apa pun yang kamu bikin di `:OnInit()`/`:OnStart()` dan berumur
sepanjang modul — connection, Instance, thread, tween — masukkan ke
`self.Janitor`.**

```lua
self.Janitor:Add(Players.PlayerAdded:Connect(onAdded), "Disconnect")
self.Janitor:Add(someInstance, "Destroy")
self.Janitor:AddPromise(somePromise)
```

Yang umurnya lebih pendek (per-ronde, per-pemain) pakai Janitor sendiri yang
di-`Add` ke `self.Janitor` supaya ikut kebersihan induknya:

```lua
local janitor = Janitor.new()
self.Janitor:Add(janitor, "Destroy", player)   -- argumen ke-3 = kunci
-- nanti pas pemain keluar:
self.Janitor:Remove(player)                     -- ini sekalian :Destroy() janitor-nya
```

Langganan `:Connect()` dan `:Observe()` dari objek remote juga mengembalikan
sesuatu yang ber-`:Disconnect()`, jadi bisa langsung masuk Janitor.

---

## 7. Akses antar modul

### Dari controller / kode konsumen — pakai ServiceMap

```lua
-- client
local Services = require(script.Parent.Parent.ServiceMap)
Services.ShopService.Buy(3):andThen(print)

-- server (dari kode yang bukan service)
local Services = require(ServerScriptService.Server.ServiceMap)
Services.ShopService:Grant(player, 3)
```

Ini yang memberi autocomplete daftar service sekaligus tipe isinya. Yang
ketangkap saat `analyze`, bukan saat main:

```
Services.ServiceNgawur                 -> Key 'ServiceNgawur' not found in table 'ServerMap'
Services.ShopService:MethodNgawur()    -> Key 'MethodNgawur' not found in table 'Self'
local x: string = ...:Grant(p, 1)      -> Expected 'string', but got 'boolean'
Services.ShopService.Buy("x")          -> Expected 'number', but got 'string'
```

`require(ServiceMap)` di body file **aman** — resolusinya lazy lewat `__index`.
Yang tidak boleh adalah *mengakses* `Services.X` di body file; lakukan dari
`:OnInit()` ke atas.

### Antar service — require langsung

```lua
local PlayerService = require(script.Parent.PlayerService)
```

**Jangan lewat ServiceMap dari dalam service.** Peta itu mengetik service
tersebut juga, jadi me-require-nya dari dalam service bikin siklus di level tipe.
Require langsung juga sudah bertipe penuh, jadi tidak ada yang hilang.

Kalau dua service saling butuh, itu tanda ada bentuk data yang harus ditarik ke
`src/Shared/`.

### `Framework.GetService(name)` — dinamis, tanpa tipe

Balikannya nilai lebar. Sisakan untuk hal dinamis seperti panel debug. Untuk kode
biasa pakai ServiceMap.

---

## 8. Networking

Tiga jenis anggota `Client`. Tidak ada satu pun paket yang perlu ditulis tangan.

### Method → RPC

```lua
-- server
type ClientSelf = typeof(ShopService.Client) & { Server: Self }

--[[ Di dalam method Client, `self` adalah tabel Client;
     service-nya sendiri ada di self.Server. ]]
function ShopService.Client.Buy(self: ClientSelf, player: Player, itemId: number): boolean
	return self.Server:Grant(player, itemId)
end
```

```lua
-- client: balikannya Promise
Services.ShopService.Buy(3)
	:andThen(function(granted: boolean) end)
	:catch(function(err: any) end)
```

Titik maupun titik-dua sama-sama jalan di client (`ShopService:Buy(3)` juga
diterima). Handler boleh yield. Timeout client **10 detik**, lalu promise-nya
reject. Jalur error pun selalu membalas, jadi client tidak pernah menggantung.

### `Framework.Signal()` → RemoteSignal

```lua
-- server
self.Client.Restocked:FireAll(itemId)
self.Client.Restocked:FireTo(player, itemId)
self.Client.Restocked:FireExcept(player, itemId)
self.Client.Restocked:Connect(function(player: Player, ...) end)   -- tembakan dari client

-- client
Services.ShopService.Restocked:Connect(function(itemId: number) end)
Services.ShopService.Restocked:Fire(...)
```

### `Framework.Property(default)` → state per pemain

```lua
-- server
self.Client.Stock:Get(player)
self.Client.Stock:Set(player, 5)
self.Client.Stock:SetAll(0)        -- semua pemain, sekaligus jadi default baru

-- client
Services.ShopService.Stock:Get()
Services.ShopService.Stock:IsReady()
Services.ShopService.Stock:Observe(function(value: number) end)
```

`:Observe` baru menembak setelah nilai asli dari server sampai — dia tidak akan
memanggil handler-mu dengan `nil` lebih dulu.

Tiap `:Set` mengirim satu pesan jaringan. Jangan dipakai untuk nilai yang berubah
tiap frame.

### Validasi payload — wajib

Payload naik lewat array referensi RemoteEvent, bukan skema byte. **Bentuknya
tidak dijamin apa-apa.** Client yang dioprek bisa mengirim apa saja:

```lua
if typeof(position) ~= "Vector3" then
	service.Log:Warn(`{player.Name} kirim position yang bukan Vector3`)
	return false
end
```

Tipe di `ClientApi.luau` hanya kontrak untuk kode client yang jujur — bukan
penjaga di server.

### Kontrak client (`src/Shared/ClientApi.luau`)

Ditulis tangan, tidak diturunkan otomatis dari service-nya, karena bentuknya
memang beda: method server `(self, player, itemId) -> boolean` muncul di client
sebagai `(itemId) -> Promise`. Luau tidak punya mapped type untuk menyimpulkan
transformasi itu.

```lua
export type ShopService = {
	Buy: (itemId: number) -> Types.Promise,
	Restocked: Types.ClientSignal<number>,
	Stock: Types.ClientProperty<number>,
}
```

Kalau tanda tangan di sini tidak cocok dengan service-nya, **yang bohong file
ini** — tidak ada yang mengeceknya otomatis.

---

## 9. Checklist nambah service

1. Buat `src/Server/Services/NamaService.luau`, akhiri `return Framework.CreateService(...)`.
2. Tambah satu baris di `src/Server/ServiceMap.luau`:
   ```lua
   NamaService = typeof(require(ServerScriptService.Server.Services.NamaService)),
   ```
3. Kalau ada tabel `Client`, tambah tipenya di `src/Shared/ClientApi.luau`.
4. Kalau client memakainya, tambah satu baris di `src/Client/ServiceMap.luau`.
5. `stylua src && selene src && luau-lsp analyze ...`

Lupa langkah 2 hanya bikin autocomplete tidak muncul — runtime tetap jalan.
Sebaliknya kalau file service dihapus tapi barisnya ketinggalan, `analyze`
langsung gagal.

---

## 10. Debugging

### Laporan boot

Selalu dicetak sekali di akhir boot:

```
[Bulungan/Server] boot selesai — 3 modul hidup: InteractService, PlayerService, ShopService
```

Kalau ada yang mati:

```
[Bulungan/Server] boot selesai SETENGAH — 1 dari 3 modul mati.

  MATI  ShopService  (OnInit)  attempt to index nil with 'Catalog'

  HIDUP PlayerService, InteractService

  Modul yang mati tetap terdaftar; GetService/GetController ke situ akan error
  dengan pesan yang menyebut fasenya, bukan "tidak ditemukan".
```

Modul yang error **diisolasi**: ditandai `Failed`, Janitor-nya dibersihkan, modul
lain jalan terus. Service yang mati tidak masuk manifest, jadi client dapat error
jelas alih-alih memanggil sesuatu yang separuh hidup.

Bahayanya game bisa jalan setengah tanpa ada yang sadar — makanya laporan di atas
wajib dibaca, bukan dilewat.

### `Framework.Inspect()`

```lua
for _, entry in Framework.Inspect() do
	print(entry.Name, entry.Status, entry.Phase, entry.Error)
end
```

`Status`: `Registered` | `Initialized` | `Started` | `Failed` | `Stopped`.

### Pesan error yang sering muncul

| Pesan | Artinya |
|---|---|
| `nggak mengembalikan hasil Framework.CreateService()` | Baris terakhir file bukan `return Framework.CreateService(...)`. |
| `"X" itu Controller, tapi ditaruh di folder Service` | File ketuker folder. |
| `GetService("X") dipanggil sebelum Framework.Start()` | Kamu mengakses `Services.X` di body file. Pindahkan ke `:OnInit()` ke atas. |
| `Service "X" gagal di fase OnInit dan nggak bisa dipakai` | X mati saat boot. Penyebabnya sudah dicetak di laporan. |
| `Service "X" nggak ada di manifest server` | X tidak punya tabel `Client`, atau X mati saat boot. |
| `RPC "X.Y" timeout setelah 10 detik` | Handler server tidak pernah membalas — biasanya yield selamanya. |
| `attempt to call a nil value` di objek remote | Salah sisi: `:Fire` di server, atau `:FireAll` di client. |

---

## 11. Batas keras & jebakan

- **Maksimal 255 pesan framework per flush** (per Heartbeat, per channel). Index
  referensi ditulis `u8`; lewat itu data rusak diam-diam. Jangan pakai jalur
  framework untuk sesuatu yang dikirim 20×/detik ke banyak pemain.
- **Maksimal 255 paket ByteNet total** lintas namespace. Framework memakai 5.
- **Tidak ada penghematan bandwidth biner di jalur framework.** Payload lewat
  `ByteNet.unknown`, di luar buffer. Yang tersisa: amplop kecil dan batching
  sekali per Heartbeat. Untuk jalur panas, lihat [NETWORKING.md](NETWORKING.md).
- **`Framework.GetService` sendiri tanpa tipe.** Pakai ServiceMap.
- **Jangan `function X:Method()`.** Selalu `function X.Method(self: Self, ...)`.
- **Jangan akses `Services.X` di body file.** Hanya dari `:OnInit()` ke atas.
- **Jangan require ServiceMap dari dalam service.** Siklus tipe.
- **Nilai enum ikut masuk buffer.** `Constants.NOTIFY_KIND` dikirim sebagai
  `uint8` — mengganti angkanya bikin server lama dan client baru salah paham.

---

## 12. Referensi API

```lua
local Framework = require(ReplicatedStorage.Framework)
```

| Fungsi | Sisi | Keterangan |
|---|---|---|
| `Framework.Start(config)` | dua-duanya | `{ Services = Instance }` atau `{ Controllers = Instance }`. Balik `Promise<BootReport>`. Sekali saja. |
| `Framework.CreateService(def)` | server | Balik `def` apa adanya, tipe utuh. |
| `Framework.CreateController(def)` | client | Sama. |
| `Framework.Signal()` | server | Penanda anggota `Client` jadi RemoteSignal. |
| `Framework.Property(default)` | server | Penanda anggota `Client` jadi RemoteProperty. |
| `Framework.GetService(name)` | dua-duanya | Tanpa tipe. Server: objek aslinya. Client: proxy. |
| `Framework.GetController(name)` | client | Tanpa tipe. |
| `Framework.OnStart()` | dua-duanya | Promise, resolve saat boot selesai. |
| `Framework.Inspect()` | dua-duanya | `{ BootEntry }` — buat panel debug. |
| `Framework.Stop()` | dua-duanya | Bongkar semuanya. |

Field yang disuntik ke modulmu: `self.Name`, `self.Janitor`, `self.Log`
(`:Info` / `:Warn` / `:Error`).

Tipe di `Framework.Types`: `Janitor`, `Promise`, `Logger`, `Connection`,
`ClientSignal<T...>`, `ServerSignal<T...>`, `ClientProperty<T>`,
`ServerProperty<T>`, `Service`, `Controller`, `Status`, `BootEntry`, `BootReport`.

---

## 13. Resep

### Rate limit per pemain

```lua
local COOLDOWN = 0.25
local lastCall: { [Player]: number } = {}

function ShopService.Client.Buy(self: ClientSelf, player: Player, itemId: number): boolean
	local now = os.clock()
	local last = lastCall[player]
	if last ~= nil and now - last < COOLDOWN then
		return false
	end
	lastCall[player] = now
	-- ...
end
```

Bersihkan `lastCall[player]` di `PlayerRemoving` supaya tabelnya tidak bocor.

### State per pemain + cleanup

Lihat `src/Server/Services/PlayerService.luau` — pola Janitor per pemain dengan
kunci, plus `:Remove(player)` saat keluar.

### Menunggu beberapa RPC sekaligus

```lua
local Promise = require(ReplicatedStorage.Packages.Promise)

Promise.all({
	Services.ShopService.Buy(1),
	Services.ShopService.Buy(2),
}):andThen(function(results) end)
```

Catatan: `:andThen` pada typed-promise membuang tipe hasilnya. Kalau butuh
balikan bertipe, pakai `:await()`:

```lua
local ok, granted = Services.ShopService.Buy(3):await()
```

### Broadcast ke semua kecuali pengirim

```lua
self.Client.Restocked:FireExcept(player, itemId)
```

### Matikan sebuah controller dari luar

```lua
Framework.GetController("InputController"):SetEnabled(false)
```
