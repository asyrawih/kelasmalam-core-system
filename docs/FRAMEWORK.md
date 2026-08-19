# Bulungan Framework

Pengganti `src/Core`. Bentuknya sengaja mirip **Knit**: service punya tabel
`Client` yang otomatis jadi remote, dan modul saling akses lewat nama.

Knit sendiri sudah **diarsipkan sejak Juli 2024**. Alasan penulisnya di
`ARCHIVAL.md`: desain string-lookup + remote dinamis bikin intellisense dan
type-safety mustahil didapat. Framework ini mengambil ergonomi Knit dengan sadar,
lalu memperbaiki hal-hal yang memang bisa diperbaiki tanpa mengorbankan ergonomi
itu — terutama soal kegagalan dan error handling.

## Peta file

| Path | Isi |
|---|---|
| `src/Framework/init.luau` | Permukaan publik. Ini satu-satunya yang perlu kamu require. |
| `src/Framework/Types.luau` | Tipe bersama. |
| `src/Framework/Internal/` | Isi perut. Jangan di-require dari luar framework. |
| `src/Server/Services/` | Modul server. Nama service = nama file. |
| `src/Client/Controllers/` | Modul client. |

## Service

```lua
local Framework = require(ReplicatedStorage.Framework)
local Types = require(ReplicatedStorage.Framework.Types)

local ShopService = ({
	Client = {
		Stock = Framework.Property(0),
		Restocked = Framework.Signal(),
	},
} :: any) :: Types.Service

--[[ Dipanggil client: ShopService.Buy(itemId) -> Promise ]]
function ShopService.Client:Buy(player: Player, itemId: number): boolean
	return self.Server:Grant(player, itemId)
end

--[[ Cuma server. Client nggak bisa memanggil ini. ]]
function ShopService:Grant(player: Player, itemId: number): boolean
	self.Client.Restocked:FireAll(itemId)
	return true
end

function ShopService:OnStart()
	self.Log:Info("siap")
end

return Framework.CreateService(ShopService)
```

Tidak ada field `Name` — nama diambil dari nama file. Ini satu hal yang lebih
bersih dari Knit, dan gratis.

Framework mengisi tiga field ke modulmu sebelum `:OnInit()`: `self.Name`,
`self.Janitor`, `self.Log`. Jangan diisi manual.

## Controller

Sama, tanpa tabel `Client`:

```lua
return Framework.CreateController(InputController)
```

## Lifecycle

| Fase | Boleh yield | Keterangan |
|---|---|---|
| `OnInit` | ya | Berurutan menurut nama file. Selesai fase ini, API modulmu harus siap dipakai. |
| `OnStart` | ya | Tiap modul di thread sendiri, tidak ditunggu. |
| `OnStop` | ya | Urutan terbalik, lalu `self.Janitor:Destroy()`. |

**`OnInit` boleh yield.** Ini beda dari `Core` lama yang melarangnya, dan itulah
yang menghapus seluruh kelas footgun "harus require Net dulu di entrypoint".

`Framework.GetService()` baru boleh dipanggil dari `:OnInit()` ke atas — jangan
di body file. Kalau kepanggil kecepetan, errornya menyebutkan itu langsung.

## Networking

Tiga jenis anggota `Client`:

**Method** → RPC. Client memanggilnya, dapat Promise.
```lua
-- server
function ShopService.Client:Buy(player, itemId) ... end
-- client
ShopService.Buy(3):andThen(print):catch(warn)
```
Titik atau titik-dua sama-sama jalan di client (`ShopService:Buy(3)` juga boleh).

**`Framework.Signal()`** → RemoteSignal dua arah.
```lua
-- server
self.Client.Restocked:FireAll(itemId)      -- juga :FireTo(player, ...), :FireExcept(player, ...)
self.Client.Restocked:Connect(function(player, ...) end)
-- client
ShopService.Restocked:Connect(function(itemId) end)
ShopService.Restocked:Fire(...)
```

**`Framework.Property(default)`** → state per-pemain.
```lua
-- server
self.Client.Stock:Set(player, 5)
self.Client.Stock:SetAll(0)
-- client
ShopService.Stock:Get()
ShopService.Stock:Observe(function(value) end)   -- ikut Janitor, punya :Disconnect()
```
`:Observe` baru menembak setelah nilai asli dari server sampai — dia tidak akan
memanggil handler-mu dengan `nil` lebih dulu.

Semua langganan (`:Connect`, `:Observe`) mengembalikan objek ber-`:Disconnect()`,
jadi bisa langsung masuk `self.Janitor` seperti connection biasa.

## Akses bertipe antar modul

`Framework.GetService("Shop")` mengembalikan nilai lebar — nama salah ketik baru
ketahuan saat runtime. Untuk kode sehari-hari pakai **ServiceMap**, yang memberi
autocomplete daftar service sekaligus tipe penuh isinya:

```lua
-- server
local Services = require(ServerScriptService.Server.ServiceMap)
Services.PlayerService:AddInteract(player)

-- client
local Services = require(script.Parent.Parent.ServiceMap)
Services.InteractService.Interact(position):andThen(print)
```

Yang ketangkap saat `analyze`, bukan saat main:

```
Services.ServiceNgawur                 -> Key 'ServiceNgawur' not found in table 'ServerMap'
Services.PlayerService:MethodNgawur()  -> Key 'MethodNgawur' not found in table 'Self'
local x: string = ...:AddInteract(p)   -> Expected 'string', but got 'number'
Services.InteractService.Interact("x") -> Expected 'Vector3', but got 'string'
```

Runtime-nya tetap lewat `Framework.GetService` — ServiceMap cuma lapisan tipe
dengan `__index` yang meneruskan. `typeof(require(...))` dihapus saat compile,
jadi tidak ada require runtime ke modul service dan tidak ada siklus.

**Menambah service:** tambahkan satu baris di `Map`. Lupa menambah hanya bikin
autocomplete-nya tidak muncul; runtime tetap jalan. Sebaliknya, kalau file
service dihapus tapi barisnya ketinggalan, `analyze` langsung gagal.

**Antar-service jangan lewat ServiceMap** — peta itu mengetik service tersebut
juga, jadi me-require-nya dari dalam service bikin siklus di level tipe. Pakai
`require(script.Parent.NamaService)` langsung; tipenya sudah penuh.

Sisi client tipenya ditulis tangan di `src/Shared/ClientApi.luau`, bukan
diturunkan dari service-nya. Alasannya bentuknya memang beda: method server
`(self, player, itemId) -> boolean` muncul di client sebagai `(itemId) -> Promise`,
dan Luau tidak punya mapped type untuk menyimpulkan transformasi itu.

## Pola penulisan modul

Dua hal di bawah wajib, dan dua-duanya ada alasannya:

```lua
local ShopService = {
	-- Diisi framework sebelum :OnInit(). Ditulis di sini supaya tipenya
	-- kebaca; nilainya tidak pernah dipakai.
	Name = "" :: string,
	Janitor = (nil :: any) :: Types.Janitor,
	Log = (nil :: any) :: Types.Logger,

	Client = {
		Stock = (Framework.Property(0) :: any) :: Types.ServerProperty<number>,
	},
}

-- self dianotasi eksplisit, bukan `function ShopService:Grant(...)`
type Self = typeof(ShopService)

function ShopService.Grant(self: Self, player: Player): boolean
	self.Log:Info("ok")
	return true
end

return Framework.CreateService(ShopService)
```

Kalau `self` dibiarkan implisit, Luau menyimpulkan bentuknya dari pemakaian lalu
bentrok dengan tipe Janitor yang generic, dan errornya membingungkan:
*"Expected 'ShopService' but got 'ShopService'"*. Anotasi eksplisit
menghilangkannya sepenuhnya.

## Kegagalan

Kamu memilih **isolasi penuh**: modul yang error di fase mana pun ditandai
`Failed`, Janitor-nya dibersihkan, dan modul lain jalan terus.

Bandingkan dengan Knit: satu `KnitInit` gagal → `Promise.all` reject → **tidak
ada satu pun `KnitStart` yang jalan** dan folder remote tidak pernah dipublikasikan.
Satu service rusak mematikan seluruh game.

Bahaya isolasi adalah game jalan setengah tanpa ada yang sadar. Karena itu boot
selalu mencetak satu laporan agregat:

```
[Bulungan/Server] boot selesai SETENGAH — 1 dari 3 modul mati.

  MATI  ShopService  (OnInit)  attempt to index nil with 'Catalog'

  HIDUP PlayerService, InteractService

  Modul yang mati tetap terdaftar; GetService/GetController ke situ akan error
  dengan pesan yang menyebut fasenya, bukan "tidak ditemukan".
```

Service yang mati **tidak masuk manifest**, jadi client dapat error jelas alih-alih
memanggil sesuatu yang separuh hidup.

## Harga yang dibayar

Ini bagian yang jujur. Pilihan desainmu punya konsekuensi nyata:

**`Framework.GetService(name)` sendiri tetap tanpa tipe.** Balikannya nilai
lebar. Pakai ServiceMap (di atas) untuk kode biasa; sisakan `GetService` untuk
hal dinamis seperti panel debug.

**Payload jaringan tidak punya skema.** Semua argumen RPC/Signal/Property lewat
`ByteNet.unknown`, yang mengirim nilainya via array referensi RemoteEvent —
**di luar buffer**. Artinya:

- Aturan payload = aturan RemoteEvent biasa, bukan skema byte.
- **Keunggulan bandwidth biner ByteNet tidak berlaku di jalur framework.** Yang
  tersisa cuma amplop kecil dan batching sekali per Heartbeat.
- Server wajib memvalidasi bentuk payload sendiri. Lihat cek `typeof(position) ~= "Vector3"`
  di `InteractService` — itu bukan paranoia, itu memang perlu.

**Batas keras yang terbawa dari ByteNet:**

- **Maksimal 255 pesan framework per flush** (per Heartbeat, per channel). Index
  referensi ditulis `u8`. Lewat itu data rusak diam-diam. Jangan pakai jalur
  framework untuk sesuatu yang dikirim 20×/detik ke banyak pemain.
- Maksimal 255 paket ByteNet total lintas namespace (ID paket `u8`). Framework
  memakai 5.

**Kalau butuh jalur panas**, definisikan paket ByteNet berskema eksplisit sendiri
dan pakai berdampingan dengan framework. Contoh lengkapnya ada di git history:
`git show 60d6009:src/Shared/Net.luau` (file itu dihapus saat refactor karena
sudah digantikan jalur framework).

## Dari `Core` lama

| Dulu | Sekarang |
|---|---|
| `Core.Load(folder)` + `Core.Start()` | `Framework.Start({ Services = ... })` |
| `Core.Get("X")` | `Framework.GetService("X")` / `GetController("X")` |
| `:Init()` / `:Start()` / `:Destroy()` | `:OnInit()` / `:OnStart()` / `:OnStop()` |
| `:Init()` dilarang yield | boleh yield |
| satu modul error → `Core.Start()` ikut error | modul itu saja yang mati |
| `Net.Interact.listen(...)` manual | `function Service.Client:Interact(player, ...)` |
| flag `listening` karena ByteNet tak bisa unlisten | `:Connect()` biasa, masuk Janitor |
