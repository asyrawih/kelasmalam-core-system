--!strict

--[[ Nilai yang dipakai bareng server & client. Bukan modul lifecycle Core. ]]

return table.freeze({
	GAME_NAME = "BULUNGAN ENGGA KE BAN",
	VERSION = "0.1.0",

	--[[ Dikirim sebagai uint8 lewat paket Net.Notify. Nilainya ikut masuk
        buffer, jadi jangan diubah/diurut ulang tanpa update dua sisi. ]]
	NOTIFY_KIND = table.freeze({
		Info = 0,
		Warning = 1,
		Error = 2,
	}),
})
