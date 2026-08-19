--!strict

--[[
    Registry — daftar semua service/controller yang terdaftar di sisi ini.

    Ini yang menopang Framework.GetService("Nama"). Karena lookup-nya string,
    registry juga menyimpan modul yang GAGAL — supaya pesan errornya bisa bilang
    "ShopService ada tapi gagal di Init", bukan "tidak ditemukan", yang bakal
    bikin orang mencari salah ketik yang tidak ada.
]]

local Types = require(script.Parent.Parent.Types)

local Registry = {}

export type Kind = "Service" | "Controller"

export type Entry = {
	Name: string,
	Kind: Kind,
	Module: any,
	Status: Types.Status,
	Error: string?,
	Phase: string?,
}

local entries: { [string]: Entry } = {}
local order: { Entry } = {}

--[[ Tabel definisi yang sudah lewat Framework.CreateService/CreateController. ]]
local declared: { [any]: Kind } = {}

function Registry.Declare(module: any, kind: Kind): ()
	declared[module] = kind
end

function Registry.KindOf(module: any): Kind?
	return declared[module]
end

function Registry.Add(entry: Entry): ()
	entries[entry.Name] = entry
	table.insert(order, entry)
end

function Registry.Find(name: string): Entry?
	return entries[name]
end

function Registry.All(): { Entry }
	return order
end

--[[
    Mengambil modul yang siap dipakai. Modul yang Failed sengaja tetap error
    di sini: memakai service setengah-jalan lebih berbahaya daripada berhenti.
]]
function Registry.Require(name: string, kind: Kind): any
	local entry = entries[name]

	if entry == nil then
		local known = {}
		for _, candidate in order do
			if candidate.Kind == kind then
				table.insert(known, candidate.Name)
			end
		end
		table.sort(known)

		error(`[Bulungan] {kind} "{name}" nggak ketemu. Yang terdaftar: {table.concat(known, ", ")}`, 3)
	end

	if entry.Kind ~= kind then
		error(`[Bulungan] "{name}" itu {entry.Kind}, bukan {kind}`, 3)
	end

	if entry.Status == "Failed" then
		error(
			`[Bulungan] {kind} "{name}" gagal di fase {entry.Phase or "?"} dan nggak bisa dipakai. `
				.. `Penyebabnya udah dicetak pas boot.`,
			3
		)
	end

	return entry.Module
end

function Registry.Reset(): ()
	table.clear(entries)
	table.clear(order)
end

return Registry
