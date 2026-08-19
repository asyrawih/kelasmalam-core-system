--!strict

--[[
    ServerBridge — mengubah tabel `Client` tiap service jadi endpoint jaringan.

    Ini bagian yang bikin framework terasa seperti Knit: kamu cukup menulis
    fungsi biasa di dalam `Client`, dan client bisa memanggilnya. Tidak ada
    skema yang perlu ditulis.
]]

local Players = game:GetService("Players")

local Log = require(script.Parent.Log)
local Remote = require(script.Parent.Remote)
local Transport = require(script.Parent.Transport)
local Types = require(script.Parent.Parent.Types)

--[[ Path khusus: client minta seluruh nilai Property miliknya saat boot. ]]
local SNAPSHOT_PATH = "__snapshot"

local ServerBridge = {}

type MethodEntry = {
	Service: Types.Service,
	Handler: (any, Player, ...any) -> ...any,
}

local methods: { [string]: MethodEntry } = {}
local signals: { [string]: any } = {}
local properties: { [string]: any } = {}
local bound = false

local logger = Log.framework("Server")

--[[
    Menyiapkan tabel Client satu service: fungsi jadi RPC, marker jadi objek.
    Dipanggil sebelum :OnInit() supaya service bisa langsung pakai
    self.Client.Sesuatu di lifecycle-nya.
]]
function ServerBridge.BindService(service: Types.Service): ()
	local clientTable = service.Client

	-- Knit compat: dari dalam method Client, self.Server nunjuk ke service-nya.
	clientTable.Server = service

	for memberName, member in clientTable do
		if memberName == "Server" then
			continue
		end

		local path = Transport.Path(service.Name, memberName)

		if type(member) == "function" then
			methods[path] = { Service = service, Handler = member }
		elseif Remote.isSignalMarker(member) then
			signals[path] = Remote.newServerSignal(path)
			clientTable[memberName] = signals[path]
		elseif Remote.isPropertyMarker(member) then
			properties[path] = Remote.newServerProperty(path, member.Default)
			clientTable[memberName] = properties[path]
		end
	end
end

--[[ Bentuk service yang diekspos, buat dikirim ke client sebagai manifest. ]]
function ServerBridge.BuildManifest(services: { Types.Service }): Transport.Manifest
	local manifest: Transport.Manifest = {}

	for _, service in services do
		local entry = {
			Methods = {} :: { string },
			Signals = {} :: { string },
			Properties = {} :: { string },
		}

		for memberName, member in service.Client do
			if memberName == "Server" then
				continue
			end

			if type(member) == "function" then
				table.insert(entry.Methods, memberName)
			elseif type(member) == "table" and member.__path ~= nil then
				-- __snapshot cuma dipunya Property; Signal nggak punya nilai
				-- untuk di-snapshot.
				if member.__snapshot ~= nil then
					table.insert(entry.Properties, memberName)
				else
					table.insert(entry.Signals, memberName)
				end
			end
		end

		-- Urutan dictionary di Luau nggak deterministik; disortir biar manifest
		-- yang sama menghasilkan JSON yang sama (gampang di-diff pas debug).
		table.sort(entry.Methods)
		table.sort(entry.Signals)
		table.sort(entry.Properties)

		manifest[service.Name] = entry
	end

	return manifest
end

local function sendSnapshot(player: Player)
	for _, property in properties do
		Transport.Packets.PropSet.sendTo({ path = property.__path, value = property.__snapshot(player) }, player)
	end
end

local function handleInvoke(id: number, path: string, packedArgs: any, player: Player)
	local entry = methods[path]
	if entry == nil then
		Transport.Packets.Response.sendTo({
			id = id,
			ok = false,
			value = `method "{path}" nggak ada di server`,
		}, player)
		return
	end

	local args: any = if type(packedArgs) == "table" then packedArgs else { n = 0 }
	local results: any

	local function call()
		results = table.pack(entry.Handler(entry.Service.Client, player, table.unpack(args, 1, args.n or #args)))
	end

	-- Handler diisolasi: error di satu RPC nggak boleh menyeret yang lain, DAN
	-- client wajib tetap dapat balasan. Client menggantung adalah kegagalan
	-- paling jahat di RPC, jadi jalur error pun selalu membalas.
	local trace = Log.protectedCall(call, nil)
	if trace ~= nil then
		logger:Error(`{path} error saat dipanggil {player.Name}\n{trace}`)
		Transport.Packets.Response.sendTo({ id = id, ok = false, value = "internal error" }, player)
		return
	end

	Transport.Packets.Response.sendTo({ id = id, ok = true, value = results }, player)
end

--[[ Mendaftarkan listener jaringan. Hanya boleh sekali seumur hidup server. ]]
function ServerBridge.Listen(): ()
	if bound then
		return
	end
	bound = true

	Transport.Packets.Invoke.listen(function(data, player)
		if player == nil then
			return
		end

		-- task.spawn: handler boleh yield, sementara callback ByteNet jalan di
		-- thread daur ulang yang nggak boleh yield.
		task.spawn(handleInvoke, data.id, data.path, data.args :: any, player)
	end)

	Transport.Packets.FireUp.listen(function(data, player)
		if player == nil then
			return
		end

		if data.path == SNAPSHOT_PATH then
			task.spawn(sendSnapshot, player)
			return
		end

		local signal = signals[data.path]
		if signal == nil then
			return
		end

		local args = data.args :: any
		if type(args) ~= "table" then
			return
		end

		signal.__deliver(player, table.unpack(args, 1, args.n or #args))
	end)

	Players.PlayerRemoving:Connect(function(player: Player)
		for _, property in properties do
			property.__forget(player)
		end
	end)
end

--[[ Dipakai laporan boot & pesan error GetService. ]]
function ServerBridge.Reset(): ()
	table.clear(methods)
	table.clear(signals)
	table.clear(properties)
end

return ServerBridge
