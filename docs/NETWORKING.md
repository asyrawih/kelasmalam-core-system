# Networking

**Jalur sehari-hari ada di [FRAMEWORK.md](FRAMEWORK.md).** Tabel `Client` sebuah
service otomatis jadi RPC, RemoteSignal, dan RemoteProperty — kamu tidak perlu
menulis satu pun paket ByteNet.

Dokumen ini untuk kasus sisanya: **jalur panas** yang butuh skema byte eksplisit,
dan batas-batas ByteNet yang tetap berlaku di bawah framework.

## Kapan perlu skema eksplisit

Framework mengirim semua payload lewat `ByteNet.unknown`, yang menaruh nilainya
di array referensi RemoteEvent — di luar buffer. Hemat untuk ditulis, tapi:

- tidak ada penghematan bandwidth biner,
- bentuk payload tidak dijamin apa-apa (server wajib memvalidasi sendiri),
- setiap pesan memakan satu slot referensi, dan slotnya cuma 255 per flush.

Begitu ada sesuatu yang dikirim berkali-kali per detik ke banyak pemain — pose,
health bar, timer — pindahkan ke paket ByteNet berskema eksplisit di luar jalur
framework. Contoh utuh yang dulu dipakai project ini masih ada di git:

```sh
git show 60d6009:src/Shared/Net.luau
```

Polanya: satu file `Shared/Net.luau` yang memanggil `ByteNet.defineNamespace`,
dengan penjaga `WaitForChild` di sisi client (client membaca hasil replikasi
server pakai `FindFirstChild`, bukan `WaitForChild`, jadi kalau client duluan
ByteNet error).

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
| `inst` | 1 | index referensi u8 |
| `unknown` | 1 | nilainya lewat referensi, **tidak** masuk buffer |
| `nothing` | 0 | paket tanpa payload |
| `optional(T)` | 1 (+ T) | 1 byte penanda |
| `array(T)` | 2 + n×T | prefix u16 → maks 65535 elemen |
| `map(K, V)` | 2 + n×(K+V) | prefix u16 → maks 65535 pasangan |
| `struct{...}` | jumlah field | urutan field aman, lihat bawah |

Pilih tipe sesempit mungkin. `uint8` untuk nilai 0–255 hemat 7 byte dibanding
`float64`, dan di paket yang dikirim 20×/detik ke 30 pemain itu kelihatan.

## Batas keras

Semuanya diverifikasi dari source `ffrostflame/bytenet@0.4.6`, bukan dari ingatan.

- **255 referensi per flush.** `inst` dan `unknown` menulis index referensi
  sebagai `u8`. Flush terjadi sekali per `Heartbeat`, dihitung per channel
  (global vs per-pemain, reliable vs unreliable). **Jalur framework memakai
  `unknown`, jadi batas ini berlaku untuk setiap pesan RPC/Signal/Property.**
- **255 paket total lintas semua namespace** — ID paket ditulis `u8`. Framework
  memakai 5.
- **`array`/`map`/`string`/`buff` maks 65535** (prefix panjang u16).
- **Unreliable ~900 byte per flush** — batas platform `UnreliableRemoteEvent`,
  dan ByteNet menggabung semua paket unreliable satu frame jadi satu buffer.
  Angka ini dari dokumentasi Roblox, bukan dicek ByteNet.
- **Semua paket dibatch per `Heartbeat`.** Memanggil `send` 10× dalam satu frame
  tidak jadi 10 kali trafik. Jangan bikin batching sendiri di atasnya.

## Jebakan

- **Jangan yield di dalam listener ByteNet mentah.** Thread-nya didaur ulang;
  yield di situ merusak daur ulangnya. Framework sudah menangani ini dengan
  `task.spawn` di setiap dispatcher — yang perlu hati-hati cuma kalau kamu
  memanggil `packet.listen()` sendiri.
- **ByteNet tidak punya API unlisten.** `listen()` cuma push ke array internal.
  Framework menyiasatinya dengan mendaftarkan satu dispatcher permanen per paket
  lalu mengelola daftar subscriber sendiri — itulah kenapa `:Connect()` framework
  bisa di-`Disconnect()` sementara `packet.listen()` tidak.
- **`inst` bisa memberi `nil`** walau tipenya bilang `Instance`, kalau
  referensinya tidak terbawa. Selalu cek sebelum dipakai.
- **Payload dari client belum dipercaya.** Tipe yang cocok cuma menjamin
  *bentuk*, bukan bahwa isinya sah — dan di jalur framework, bentuknya pun tidak
  dijamin.
- **Urutan field `struct` aman.** Server menentukan index tiap field lalu
  mereplikasikan petanya ke client, jadi urutan iterasi dictionary yang berbeda
  antara dua sisi tidak membuat data tertukar.
- **Jangan bercabang run-context di file skema.** Client mencocokkan struct
  berdasarkan urutan pembuatannya, jadi server dan client wajib mengeksekusi
  deklarasi yang sama persis dengan urutan yang sama.
- **Nilai enum ikut masuk buffer.** `Constants.NOTIFY_KIND` dikirim sebagai
  `uint8` — mengganti angkanya berarti server lama dan client baru salah paham.
