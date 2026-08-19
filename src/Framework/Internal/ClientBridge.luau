--!strict

--[[
    ClientBridge — membangun proxy service di sisi client dari manifest.

    Client nggak punya definisi service sama sekali; yang dia tahu cuma manifest
    (nama service + nama anggotanya). Dari situ dibangun tabel proxy:
      - method    -> fungsi yang mengembalikan Promise
      - signal    -> objek dengan :Connect / :Fire
      - property  -> objek dengan :Get / :Observe
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Log = require(script.Parent.Log)
local Promise = require(ReplicatedStorage.Packages.Promise)
local Remote = require(script.Parent.Remote)
local Transport = require(script.Parent.Transport)

--[[ Berapa lama client nunggu balasan sebelum promise-nya ditolak. ]]
local INVOKE_TIMEOUT = 10

local SNAPSHOT_PATH = "__snapshot"

local ClientBridge = {}

type Pending = {
	Resolve: (...any) -> (),
	Reject: (...any) -> (),
	Path: string,
}

local pending: { [number]: Pending } = {}
local signals: { [string]: any } = {}
local properties: { [string]: any } = {}
local proxies: { [string]: any } = {}
local nextId = 0
local bound = false

local logger = Log.framework("Client")

--[[
    id dibawa balik server apa adanya buat mencocokkan balasan. Karena uint16,
    nomornya wrap di 65536 — makanya id yang masih pending dilompati, bukan
    ditimpa diam-diam.
]]
local function takeId(): number
	for _ = 1, 65535 do
		nextId = (nextId % 65535) + 1
		if pending[nextId] == nil then
			return nextId
		end
	end

	error("[Bulungan/Client] 65535 RPC nggak kejawab sekaligus — ada yang salah")
end

local function invoke(path: string, ...: any)
	local args = table.pack(...)

	return Promise.new(function(resolve, reject, onCancel)
		local id = takeId()

		pending[id] = { Resolve = resolve, Reject = reject, Path = path }

		onCancel(function()
			pending[id] = nil
		end)

		Transport.Packets.Invoke.send({ id = id, path = path, args = args })

		-- Tanpa ini, RPC yang balasannya nggak pernah datang bikin pemanggilnya
		-- nunggu selamanya.
		task.delay(INVOKE_TIMEOUT, function()
			local entry = pending[id]
			if entry == nil or entry.Path ~= path then
				return
			end

			pending[id] = nil
			reject(`[Bulungan] RPC "{path}" timeout setelah {INVOKE_TIMEOUT} detik`)
		end)
	end)
end

--[[ Membangun tabel proxy untuk semua service di manifest. ]]
function ClientBridge.Build(manifest: Transport.Manifest): ()
	for serviceName, entry in manifest do
		local proxy: { [string]: any } = {}

		for _, methodName in entry.Methods do
			local path = Transport.Path(serviceName, methodName)

			--[[
                Terima dua-duanya: Shop.Buy(x) dan Shop:Buy(x).
                Objek remote (Signal/Property) pakai titik-dua, jadi orang
                pasti sesekali refleks nulis titik-dua di method juga. Kalau
                argumen pertama ternyata proxy-nya sendiri, itu pemanggilan
                titik-dua — buang.
            ]]
			proxy[methodName] = function(...: any)
				local args = table.pack(...)

				if args.n > 0 and args[1] == proxy then
					return invoke(path, table.unpack(args, 2, args.n))
				end

				return invoke(path, table.unpack(args, 1, args.n))
			end
		end

		for _, signalName in entry.Signals do
			local path = Transport.Path(serviceName, signalName)
			signals[path] = Remote.newClientSignal(path)
			proxy[signalName] = signals[path]
		end

		for _, propertyName in entry.Properties do
			local path = Transport.Path(serviceName, propertyName)
			properties[path] = Remote.newClientProperty(path, nil)
			proxy[propertyName] = properties[path]
		end

		proxies[serviceName] = proxy
	end
end

--[[ Mendaftarkan listener jaringan. Hanya sekali seumur hidup client. ]]
function ClientBridge.Listen(): ()
	if bound then
		return
	end
	bound = true

	Transport.Packets.Response.listen(function(data)
		local entry = pending[data.id]
		if entry == nil then
			-- Balasan telat (sudah kadung timeout) atau id asing.
			return
		end

		pending[data.id] = nil

		local value = data.value :: any

		-- task.spawn: handler promise boleh yield, callback ByteNet nggak.
		if data.ok then
			task.spawn(function()
				if type(value) == "table" then
					entry.Resolve(table.unpack(value, 1, value.n or #value))
				else
					entry.Resolve()
				end
			end)
		else
			task.spawn(entry.Reject, tostring(value))
		end
	end)

	Transport.Packets.Fire.listen(function(data)
		local signal = signals[data.path]
		if signal == nil then
			return
		end

		local args = data.args :: any
		if type(args) ~= "table" then
			return
		end

		signal.__deliver(table.unpack(args, 1, args.n or #args))
	end)

	Transport.Packets.PropSet.listen(function(data)
		local property = properties[data.path]
		if property == nil then
			return
		end

		property.__deliver(data.value :: any)
	end)
end

--[[ Minta server mengirim seluruh nilai Property milik pemain ini. ]]
function ClientBridge.RequestSnapshot(): ()
	Transport.Packets.FireUp.send({ path = SNAPSHOT_PATH, args = { n = 0 } })
end

function ClientBridge.GetService(name: string): any
	local proxy = proxies[name]
	if proxy == nil then
		local known = {}
		for serviceName in proxies do
			table.insert(known, serviceName)
		end
		table.sort(known)

		error(
			`[Bulungan] Service "{name}" nggak ada di manifest server. `
				.. `Yang tersedia: {table.concat(known, ", ")}. `
				.. `Service cuma kelihatan dari client kalau tabel Client-nya nggak kosong.`,
			2
		)
	end

	return proxy
end

function ClientBridge.HasService(name: string): boolean
	return proxies[name] ~= nil
end

function ClientBridge.Log(): any
	return logger
end

return ClientBridge
