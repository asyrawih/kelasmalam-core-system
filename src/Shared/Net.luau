--!strict

--[[
    Net — satu-satunya tempat definisi paket jaringan.

    Semua trafik server<->client lewat sini supaya bentuk datanya cuma ditulis
    sekali dan dipakai bareng dua sisi. Modul lain jangan bikin RemoteEvent
    sendiri; tambah paket baru di tabel di bawah.

    Modul ini WAJIB di-require dari init.server/init.client sebelum Core.Load().
    Alasannya, di client dua hal ini yield:
        1. require(ByteNet) -> ReplicatedStorage:WaitForChild("BytenetStorage")
        2. defineNamespace() -> butuh data namespace yang direplikasi server
    Sementara Core.Load()/:Init() nggak boleh yield. Jadi yield-nya dibayar
    sekali di entrypoint; sesudah itu modul mana pun yang require Net dapat
    hasilnya dari require cache tanpa nunggu.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local ByteNet = require(ReplicatedStorage.Packages.ByteNet)

local NAMESPACE = "Bulungan"

-- Nama folder internal ByteNet 0.4.6 (lihat replicated/values.luau di package).
-- Dipin di sini supaya kalau namanya berubah pas update package, yang perlu
-- diperbaiki cuma satu baris.
local BYTENET_STORAGE = "BytenetStorage"

if RunService:IsClient() then
	-- defineNamespace() di client baca StringValue hasil replikasi server pakai
	-- FindFirstChild, bukan WaitForChild. Kalau client sampai sini duluan,
	-- ByteNet error "attempt to index nil". Jadi kita yang nunggu.
	ReplicatedStorage:WaitForChild(BYTENET_STORAGE):WaitForChild(NAMESPACE)
end

--[[
    Aturan isi paket:
        - Pilih tipe sesempit mungkin (uint8 buat 0-255, jangan float64).
        - Paket client->server itu input yang belum dipercaya. Validasi di server.
        - Buat data yang boleh hilang dan sering dikirim (posisi tiap frame),
          tambahin `reliabilityType = "unreliable"` biar nggak numpuk di antrean.
]]
local Net = ByteNet.defineNamespace(NAMESPACE, function()
	return {
		--[[ Client -> Server. Pemain menekan tombol interaksi. ]]
		Interact = ByteNet.definePacket({
			value = ByteNet.struct({
				position = ByteNet.vec3,
			}),
		}),

		--[[ Server -> Client. Pesan singkat buat ditampilkan ke pemain.
            `kind` diisi dari Constants.NOTIFY_KIND. ]]
		Notify = ByteNet.definePacket({
			value = ByteNet.struct({
				kind = ByteNet.uint8,
				message = ByteNet.string,
			}),
		}),
	}
end)

return Net
