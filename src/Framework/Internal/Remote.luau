--!strict

--[[
    RemoteSignal dan RemoteProperty — dua anggota tabel `Client` selain method.

    Pola markernya sama seperti Knit: Framework.Signal() dan Framework.Property()
    cuma mengembalikan penanda, dan baru ditukar jadi objek sungguhan saat
    Framework.Start() tahu nama service + nama anggotanya (dua-duanya dipakai
    jadi `path` di amplop jaringan).

    Semua method publik dipanggil pakai titik-dua (obj:FireAll(...)) biar sama
    kayak Knit. Field yang diawali __ itu milik framework, jangan disentuh.
]]

local Transport = require(script.Parent.Transport)

local Remote = {}

local SIGNAL_MARKER = "BulunganSignalMarker"
local PROPERTY_MARKER = "BulunganPropertyMarker"

export type SignalMarker = { __marker: string }
export type PropertyMarker = { __marker: string, Default: any }

function Remote.signalMarker(): SignalMarker
	return { __marker = SIGNAL_MARKER }
end

function Remote.propertyMarker(default: any): PropertyMarker
	return { __marker = PROPERTY_MARKER, Default = default }
end

function Remote.isSignalMarker(value: any): boolean
	return type(value) == "table" and rawget(value, "__marker") == SIGNAL_MARKER
end

function Remote.isPropertyMarker(value: any): boolean
	return type(value) == "table" and rawget(value, "__marker") == PROPERTY_MARKER
end

--[[
    Daftar handler minimal. Sengaja bukan package Signal terpisah biar framework
    nggak nambah dependency, dan Disconnect aman dipanggil dari dalam handler
    karena kita mengiterasi salinan.
]]
local function createHandlers()
	local handlers: { (...any) -> () } = {}

	local function connect(handler: (...any) -> ())
		table.insert(handlers, handler)

		return {
			Disconnect = function()
				local index = table.find(handlers, handler)
				if index ~= nil then
					table.remove(handlers, index)
				end
			end,
		}
	end

	local function emit(...: any)
		local snapshot = table.clone(handlers)
		for _, handler in snapshot do
			-- task.spawn: handler boleh yield, dan yang error nggak menyeret
			-- handler lain di signal yang sama.
			task.spawn(handler, ...)
		end
	end

	return connect, emit
end

-- ============================ RemoteSignal ============================

--[[ Sisi server. :Connect menerima tembakan dari client, handler-nya (player, ...). ]]
function Remote.newServerSignal(path: string)
	local connect, emit = createHandlers()

	return {
		__path = path,
		__deliver = emit,

		Connect = function(_self: any, handler: (...any) -> ())
			return connect(handler)
		end,

		FireTo = function(_self: any, player: Player, ...: any)
			Transport.Packets.Fire.sendTo({ path = path, args = table.pack(...) }, player)
		end,

		FireAll = function(_self: any, ...: any)
			Transport.Packets.Fire.sendToAll({ path = path, args = table.pack(...) })
		end,

		FireExcept = function(_self: any, except: Player, ...: any)
			Transport.Packets.Fire.sendToAllExcept({ path = path, args = table.pack(...) }, except)
		end,
	}
end

--[[ Sisi client. :Connect menerima tembakan dari server, handler-nya (...). ]]
function Remote.newClientSignal(path: string)
	local connect, emit = createHandlers()

	return {
		__path = path,
		__deliver = emit,

		Connect = function(_self: any, handler: (...any) -> ())
			return connect(handler)
		end,

		Fire = function(_self: any, ...: any)
			Transport.Packets.FireUp.send({ path = path, args = table.pack(...) })
		end,
	}
end

-- =========================== RemoteProperty ===========================

--[[
    Sisi server. Nilai disimpan per pemain, dengan satu nilai default buat yang
    belum pernah di-Set. Tiap :Set mengirim satu pesan jaringan — jangan dipakai
    untuk nilai yang berubah tiap frame.
]]
function Remote.newServerProperty(path: string, default: any)
	local perPlayer: { [Player]: any } = {}

	local function currentFor(player: Player): any
		local value = perPlayer[player]
		if value == nil then
			return default
		end
		return value
	end

	return {
		__path = path,
		__snapshot = currentFor,

		--[[ Dipanggil framework pas pemain keluar, biar tabelnya nggak bocor. ]]
		__forget = function(player: Player)
			perPlayer[player] = nil
		end,

		Get = function(_self: any, player: Player): any
			return currentFor(player)
		end,

		Set = function(_self: any, player: Player, value: any)
			perPlayer[player] = value
			Transport.Packets.PropSet.sendTo({ path = path, value = value }, player)
		end,

		--[[ Set nilai yang sama ke semua pemain, sekaligus jadi default baru. ]]
		SetAll = function(_self: any, value: any)
			default = value
			table.clear(perPlayer)
			Transport.Packets.PropSet.sendToAll({ path = path, value = value })
		end,
	}
end

--[[ Sisi client. Read-only; yang boleh mengubah cuma server. ]]
function Remote.newClientProperty(path: string, default: any)
	local connect, emit = createHandlers()
	local current: any = default
	local received = false

	return {
		__path = path,

		--[[ Dipanggil framework pas PropSet datang. ]]
		__deliver = function(value: any)
			current = value
			received = true
			emit(value)
		end,

		Get = function(_self: any): any
			return current
		end,

		--[[ Sudah pernah dapat nilai dari server, atau masih nilai awal? ]]
		IsReady = function(_self: any): boolean
			return received
		end,

		--[[
            Panggil handler sekarang dengan nilai saat ini, lalu tiap kali
            berubah. Mengembalikan objek yang punya :Disconnect().
        ]]
		Observe = function(_self: any, handler: (value: any) -> ())
			local connection = connect(handler)

			-- Cuma tembak langsung kalau nilainya sudah beneran datang dari
			-- server. Kalau belum, handler-nya bakal kena `nil` dulu baru nilai
			-- asli sepersekian detik kemudian — dan pemanggilnya nggak punya
			-- cara membedakan "belum sampai" dari "memang nil".
			if received then
				task.spawn(handler, current)
			end

			return connection
		end,
	}
end

return Remote
