# Network Layer

Semua trafik server↔client lewat **ByteNet** (`ffrostflame/bytenet@0.4.6` di Wally).
Jangan bikin `RemoteEvent` sendiri — tambah paket di `src/Shared/Net.luau`.

Kenapa ByteNet: payload di-serialize jadi `buffer` biner, jadi jauh lebih hemat
bandwidth daripada RemoteEvent polos, dan bentuk datanya ikut ke-type-check
Luau. Kirim payload salah bentuk = error waktu compile, bukan bug runtime.

## Peta file

| File | Isi |
|---|---|
| `src/Shared/Net.luau` | Definisi semua paket. Satu-satunya sumber kebenaran. |
| `src/Server/Modules/NetworkService.luau` | Pintu masuk/keluar paket di server. |
| `src/Client/Modules/NetworkController.luau` | Pintu masuk/keluar paket di client. |
| `src/Server/Modules/NetDemoService.luau` | **Contoh** — pose unreliable + request-response. |
| `src/Client/Modules/NetDemoController.luau` | **Contoh** — pasangannya di client. |

Modul contoh aman dihapus. Buat mematikannya tanpa menghapus:
`Constants.NET_DEMO = false`.

## Nambah paket

1. Definisikan di `src/Shared/Net.luau`, di dalam `defineNamespace`:

   ```lua
   DoorOpened = ByteNet.definePacket({
       value = ByteNet.struct({
           doorId = ByteNet.uint16,
           byPlayer = ByteNet.inst,
       }),
   }),
   ```

2. Kirim. Server: `sendTo(data, player)`, `sendToAll(data)`,
   `sendToList(data, players)`, `sendToAllExcept(data, player)`.
   Client cuma punya `send(data)`.

3. Terima, lewat `listen` di `:Init()` modul Network* yang sesuai.

Method yang salah konteks **nggak error** — nilainya `nil`, jadi jatuhnya
"attempt to call a nil value". Kalau ketemu itu, cek kamu manggil `send` di
server atau `sendToAll` di client.

## Tipe data & ukurannya

| Tipe | Byte | Catatan |
|---|---|---|
| `bool` | 1 | |
| `uint8` / `int8` | 1 | `uint8` = 0–255 |
| `uint16` / `int16` | 2 | `uint16` = 0–65535 |
| `uint32` / `int32` | 4 | |
| `float32` | 4 | cukup buat sudut, persen, HP |
| `float64` | 8 | pakai kalau presisi penuh memang perlu |
| `vec2` | 8 | 2 × f32 |
| `vec3` | 12 | 3 × f32 |
| `cframe` | 24 | **lossy**: disimpan jadi posisi + Euler XYZ f32 |
| `string` | 2 + panjang | prefix u16 → maks 65535 byte |
| `buff` | 2 + panjang | prefix u16 |
| `inst` | 1 | index referensi u8 — lihat batas di bawah |
| `unknown` | 1 | escape hatch: nilainya lewat referensi, **nggak** masuk buffer |
| `nothing` | 0 | paket tanpa payload |
| `optional(T)` | 1 (+ T) | 1 byte penanda, isinya cuma ditulis kalau ada |
| `array(T)` | 2 + n×T | prefix u16 → maks 65535 elemen |
| `map(K, V)` | 2 + n×(K+V) | prefix u16 → maks 65535 pasangan |
| `struct{...}` | jumlah field | urutan field aman, lihat bawah |

Pilih tipe sesempit mungkin. `uint8` buat nilai 0–255 hemat 7 byte dibanding
`float64`, dan di paket yang dikirim 20×/detik ke 30 pemain itu kelihatan.

## Batas keras

- **255 Instance per flush.** `inst` menulis index referensi sebagai u8. Flush
  terjadi sekali per `Heartbeat`, dan hitungannya per channel (global vs
  per-pemain, reliable vs unreliable). Buat server ramai, ganti `inst` dengan
  index pemain `uint8`/`uint16` bikinan sendiri.
- **`array`/`map`/`string`/`buff` maks 65535** (prefix panjangnya u16).
- **Unreliable ~900 byte per flush.** `UnreliableRemoteEvent` punya batas
  ukuran Roblox, dan ByteNet menggabung semua paket unreliable satu frame jadi
  satu buffer. Lewat batas = paket dibuang.
- **Semua paket dibatch per `Heartbeat`.** Manggil `send` 10× dalam satu frame
  nggak bikin 10 kali trafik — semuanya nempel di satu buffer. Jadi jangan
  bikin batching sendiri di atasnya.

## Pola

### Fire-and-forget

Paling umum. Client kirim niat, server yang memutuskan.

```lua
-- client
Net.Interact.send({ position = character:GetPivot().Position })

-- server
Net.Interact.listen(function(data, player)
    if player == nil then return end
    -- validasi di sini
end)
```

### Unreliable frekuensi tinggi

Buat data yang selalu ada versi barunya sebentar lagi (pose, kesehatan, timer).
Paket hilang nggak perlu dikirim ulang.

```lua
PoseUpdate = ByteNet.definePacket({
    value = ByteNet.struct({ position = ByteNet.vec3, yaw = ByteNet.float32 }),
    reliabilityType = "unreliable",
}),
```

Rate limit-nya **wajib dipaksakan di server**, bukan cuma di client — lihat
`POSE_MIN_INTERVAL` di `NetDemoService`. Client yang dioprek bisa kirim tiap
frame, dan tiap paket masuk berarti satu broadcast ke semua orang.

### Request-response

ByteNet nggak punya RPC. Bikin dua paket dan bawa `requestId` sendiri; server
wajib mengembalikannya apa adanya **termasuk di jalur gagal**, kalau nggak
thread pemanggil menggantung sampai timeout.

Implementasi lengkapnya ada di `NetDemoController:Buy()` — pending table
`requestId -> thread`, `coroutine.yield()` di pemanggil, `task.spawn(thread, ...)`
di listener, plus `task.delay` sebagai timeout. Karena `requestId` itu `uint16`,
nomornya wrap di 65536; makanya timeout mencocokkan identitas thread, bukan cuma
ada/nggaknya entri.

Fungsi seperti ini **yield**, jadi jangan dipanggil dari `:Init()`.

## Jebakan

- **`:Init()` nggak boleh yield**, dan definisi namespace ByteNet di client
  *yield*. Makanya `Net.luau` di-require dari `init.server.luau`/`init.client.luau`
  sebelum `Core.Load()`. Alasan lengkapnya ada di komentar `Net.luau`.
- **Listener nggak bisa dilepas.** ByteNet 0.4.x cuma punya `listen()`, nggak ada
  unlisten. Jadi listener nggak bisa diserahkan ke Janitor — daftarkan sekali di
  `:Init()` dan matikan lewat flag `listening` di `:Destroy()`.
- **Jangan yield di dalam listener.** Thread-nya didaur ulang ByteNet; yield di
  situ merusak daur ulangnya. Lempar ke `task.spawn`/`task.defer`.
- **`inst` bisa ngasih `nil`** walau tipenya bilang `Instance`, kalau
  referensinya nggak kebawa. Selalu cek sebelum dipakai.
- **Payload dari client itu belum dipercaya.** Tipe yang cocok cuma menjamin
  *bentuk*-nya, bukan isinya sah. `itemId` yang bertipe `uint16` tetap bisa
  berisi item yang nggak ada di katalog.
- **Urutan field `struct` aman.** Server yang menentukan index tiap field lalu
  mereplikasikan petanya ke client, jadi urutan iterasi dictionary yang beda
  antara dua sisi nggak bikin data ketuker.
- **Nilai enum ikut masuk buffer.** `Constants.NOTIFY_KIND` dikirim sebagai
  `uint8` — ganti angkanya berarti server lama dan client baru salah paham.
