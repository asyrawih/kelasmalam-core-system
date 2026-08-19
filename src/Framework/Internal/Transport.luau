--!strict

--[[
    Transport — amplop jaringan milik framework.

    Semua RPC, signal, dan property framework lewat 5 paket ByteNet di bawah.
    Payload-nya `ByteNet.unknown`, yang menulis satu index referensi ke buffer
    dan mengirim nilai aslinya lewat array referensi RemoteEvent — DI LUAR
    buffer. Konsekuensinya, sesuai desain yang kamu pilih:

      - Aturan payload = aturan RemoteEvent biasa, bukan skema byte. Tabel,
        string, Instance, semuanya boleh, tanpa deklarasi tipe.
      - Keunggulan bandwidth biner ByteNet TIDAK berlaku di jalur ini. Yang
        tersisa: amplop kecil dan batching sekali per Heartbeat.
      - Batas keras ikut terbawa: index referensi ditulis u8, jadi maksimal
        255 pesan framework per flush (per Heartbeat, per channel). Lewat itu
        data rusak diam-diam. Buat jalur 20x/detik, pakai paket eksplisit di
        Shared/Net.luau, jangan lewat sini.

    Namespace-nya sengaja terpisah dari "Bulungan" milik Shared/Net.luau supaya
    dua-duanya bisa berkembang tanpa saling mengunci urutan deklarasi struct.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local ByteNet = require(ReplicatedStorage.Packages.ByteNet)

local NAMESPACE = "BulunganFramework"

-- Nama folder internal ByteNet 0.4.6 (replicated/values.luau di package).
local BYTENET_STORAGE = "BytenetStorage"

--[[ Nama StringValue berisi manifest layanan. Lihat Transport.PublishManifest. ]]
local MANIFEST_NAME = "BulunganManifest"

if RunService:IsClient() then
	-- defineNamespace() di client membaca hasil replikasi server pakai
	-- FindFirstChild, bukan WaitForChild. Kalau client duluan, ByteNet error
	-- "attempt to index nil". Jadi kita yang nunggu.
	ReplicatedStorage:WaitForChild(BYTENET_STORAGE):WaitForChild(NAMESPACE)
end

local packets = ByteNet.defineNamespace(NAMESPACE, function()
	return {
		--[[ Client -> Server. `path` = "NamaService.NamaMethod". ]]
		Invoke = ByteNet.definePacket({
			value = ByteNet.struct({
				id = ByteNet.uint16,
				path = ByteNet.string,
				args = ByteNet.unknown,
			}),
		}),

		--[[ Server -> Client. Balasan Invoke, `id` dikembalikan apa adanya. ]]
		Response = ByteNet.definePacket({
			value = ByteNet.struct({
				id = ByteNet.uint16,
				ok = ByteNet.bool,
				value = ByteNet.unknown,
			}),
		}),

		--[[ Server -> Client. Signal ditembakkan server. ]]
		Fire = ByteNet.definePacket({
			value = ByteNet.struct({
				path = ByteNet.string,
				args = ByteNet.unknown,
			}),
		}),

		--[[ Client -> Server. Signal ditembakkan client. ]]
		FireUp = ByteNet.definePacket({
			value = ByteNet.struct({
				path = ByteNet.string,
				args = ByteNet.unknown,
			}),
		}),

		--[[ Server -> Client. Nilai baru sebuah Property. ]]
		PropSet = ByteNet.definePacket({
			value = ByteNet.struct({
				path = ByteNet.string,
				value = ByteNet.unknown,
			}),
		}),
	}
end)

local Transport = {}

Transport.Packets = packets
Transport.Namespace = NAMESPACE

--[[
    Manifest = bentuk semua service yang diekspos, dalam JSON.

    Client butuh ini karena `path` di amplop cuma string: tanpa manifest, client
    nggak bisa tahu `Shop.Stock` itu method, signal, atau property. Knit
    menyelesaikannya dengan merefleksikan folder remote; kita pakai satu
    StringValue supaya nggak perlu bikin Instance per anggota.
]]
export type Manifest = {
	[string]: {
		Methods: { string },
		Signals: { string },
		Properties: { string },
	},
}

local HttpService = game:GetService("HttpService")

--[[ Dipanggil server sekali di akhir boot. ]]
function Transport.PublishManifest(manifest: Manifest): ()
	local value = Instance.new("StringValue")
	value.Name = MANIFEST_NAME
	value.Value = HttpService:JSONEncode(manifest)
	value.Parent = ReplicatedStorage
end

--[[
    Dipanggil client saat boot. YIELD sampai server menerbitkan manifest —
    aman karena fase boot framework memang boleh yield.
]]
function Transport.AwaitManifest(): Manifest
	local value = ReplicatedStorage:WaitForChild(MANIFEST_NAME) :: StringValue
	return HttpService:JSONDecode(value.Value) :: Manifest
end

--[[ Menggabung nama service dan anggotanya jadi path amplop. ]]
function Transport.Path(serviceName: string, memberName: string): string
	return `{serviceName}.{memberName}`
end

return Transport
