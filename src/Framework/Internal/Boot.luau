--!strict

--[[
    Boot — urutan menghidupkan seluruh modul.

    Fase:
      1. Register  — require tiap ModuleScript anak langsung, urut nama.
      2. Bind      — (server) tabel Client jadi endpoint jaringan.
      3. Wire      — (client) tunggu manifest, bangun proxy service.
      4. Init      — :OnInit() tiap modul, berurutan. BOLEH yield.
      5. Start     — :OnStart() tiap modul, di thread sendiri.

    Kamu memilih ISOLASI PENUH: modul yang error di fase mana pun ditandai
    Failed, Janitor-nya dibersihkan, dan modul lain jalan terus. Ini bikin game
    tahan banting, tapi juga bikin game bisa jalan setengah tanpa ada yang
    sadar. Itu sebabnya boot selalu mencetak SATU laporan agregat di akhir —
    supaya "5 dari 7 modul hidup" nggak tenggelam di antara warn yang terpencar.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Janitor = require(ReplicatedStorage.Packages.Janitor)
local Log = require(script.Parent.Log)
local Registry = require(script.Parent.Registry)
local Types = require(script.Parent.Parent.Types)

local Boot = {}

local newJanitor: () -> Types.Janitor = Janitor.new

--[[
	Loader-nya di-cast sekali di sini. Framework ini memang me-require Instance
	yang baru diketahui saat runtime, dan luau-lsp nggak bisa menelusuri itu —
	kalau dibiarkan, tiap analyze bakal ngeluh "unsupported path".
]]
local requireModule: (ModuleScript) -> any = require :: any

local function markFailed(entry: Registry.Entry, phase: string, trace: string, logger: Types.Logger)
	entry.Status = "Failed"
	entry.Phase = phase
	entry.Error = trace

	logger:Error(`{entry.Name}:{phase}() error — modul ini dimatikan, yang lain jalan terus\n{trace}`)

	-- Apa pun yang sempat dipasang modul ini dibongkar, biar nggak ada
	-- connection setengah hidup dari modul yang sudah dinyatakan mati.
	local ok = pcall(function()
		entry.Module.Janitor:Destroy()
	end)
	if not ok then
		logger:Warn(`{entry.Name}: Janitor gagal dibersihkan setelah error di {phase}`)
	end
end

--[[
    Mendaftarkan semua ModuleScript anak langsung dari container.
    ModuleScript bersarang sengaja diabaikan — itu dianggap helper privat.
]]
function Boot.Register(container: Instance, kind: Registry.Kind, logger: Types.Logger): ()
	local children = container:GetChildren()
	table.sort(children, function(a: Instance, b: Instance)
		return a.Name < b.Name
	end)

	for _, child in children do
		if not child:IsA("ModuleScript") then
			continue
		end

		local name = child.Name

		if Registry.Find(name) ~= nil then
			logger:Error(`Nama modul dobel: "{name}". Yang kedua dilewati.`)
			continue
		end

		local module: any
		local function load()
			module = requireModule(child)
		end

		local trace = Log.protectedCall(load, nil)
		if trace ~= nil then
			Registry.Add({ Name = name, Kind = kind, Module = {}, Status = "Failed", Phase = "Register", Error = trace })
			logger:Error(`Gagal require "{name}" — dilewati\n{trace}`)
			continue
		end

		local declaredKind = Registry.KindOf(module)
		if declaredKind == nil then
			local hint = if kind == "Service" then "Framework.CreateService" else "Framework.CreateController"
			local trace2 = `"{name}" nggak mengembalikan hasil {hint}(). `
				.. `Pastikan baris terakhir file-nya: return {hint}(NamaModul)`
			Registry.Add({
				Name = name,
				Kind = kind,
				Module = {},
				Status = "Failed",
				Phase = "Register",
				Error = trace2,
			})
			logger:Error(trace2)
			continue
		end

		if declaredKind ~= kind then
			local trace3 = `"{name}" itu {declaredKind}, tapi ditaruh di folder {kind}.`
			Registry.Add({
				Name = name,
				Kind = kind,
				Module = {},
				Status = "Failed",
				Phase = "Register",
				Error = trace3,
			})
			logger:Error(trace3)
			continue
		end

		module.Name = name
		module.Janitor = newJanitor()
		module.Log = Log.new(name)

		Registry.Add({ Name = name, Kind = kind, Module = module, Status = "Registered" })
	end
end

--[[ Menjalankan :OnInit() semua modul yang masih sehat, berurutan. Boleh yield. ]]
function Boot.Init(logger: Types.Logger): ()
	for _, entry in Registry.All() do
		if entry.Status ~= "Registered" then
			continue
		end

		local onInit = entry.Module.OnInit
		if type(onInit) ~= "function" then
			entry.Status = "Initialized"
			continue
		end

		local trace = Log.protectedCall(function()
			onInit(entry.Module)
		end, nil)

		if trace ~= nil then
			markFailed(entry, "OnInit", trace, logger)
			continue
		end

		entry.Status = "Initialized"
	end
end

--[[
    Menjalankan :OnStart() tiap modul di thread sendiri.
    Framework nggak menunggu selesai — Start memang tempat kerja panjang.
]]
function Boot.Start(logger: Types.Logger): ()
	for _, entry in Registry.All() do
		if entry.Status ~= "Initialized" then
			continue
		end

		local onStart = entry.Module.OnStart
		entry.Status = "Started"

		if type(onStart) ~= "function" then
			continue
		end

		task.spawn(function()
			local trace = Log.protectedCall(function()
				onStart(entry.Module)
			end, nil)

			if trace ~= nil then
				markFailed(entry, "OnStart", trace, logger)
			end
		end)
	end
end

--[[ Membongkar semua modul, urutan terbalik. ]]
function Boot.Stop(logger: Types.Logger): ()
	local all = Registry.All()

	for index = #all, 1, -1 do
		local entry = all[index]
		if entry.Status == "Failed" or entry.Status == "Stopped" then
			continue
		end

		local onStop = entry.Module.OnStop
		if type(onStop) == "function" then
			local trace = Log.protectedCall(function()
				onStop(entry.Module)
			end, nil)

			if trace ~= nil then
				logger:Error(`{entry.Name}:OnStop() error — teardown lanjut\n{trace}`)
			end
		end

		pcall(function()
			entry.Module.Janitor:Destroy()
		end)

		entry.Status = "Stopped"
	end
end

--[[ Satu laporan agregat, dicetak sekali di akhir boot. ]]
function Boot.Report(side: string): Types.BootReport
	local entries: { Types.BootEntry } = {}
	local failed = 0
	local okNames: { string } = {}

	for _, entry in Registry.All() do
		table.insert(entries, {
			Name = entry.Name,
			Status = entry.Status,
			Phase = entry.Phase,
			Error = entry.Error,
		})

		if entry.Status == "Failed" then
			failed += 1
		else
			table.insert(okNames, entry.Name)
		end
	end

	local total = #entries

	if failed == 0 then
		print(`[Bulungan/{side}] boot selesai — {total} modul hidup: {table.concat(okNames, ", ")}`)
	else
		local lines = { `[Bulungan/{side}] boot selesai SETENGAH — {failed} dari {total} modul mati.`, "" }

		for _, entry in Registry.All() do
			if entry.Status == "Failed" then
				local firstLine = string.split(entry.Error or "?", "\n")[1]
				table.insert(lines, `  MATI  {entry.Name}  ({entry.Phase or "?"})  {firstLine}`)
			end
		end

		table.insert(lines, "")
		table.insert(lines, `  HIDUP {table.concat(okNames, ", ")}`)
		table.insert(lines, "")
		table.insert(lines, "  Modul yang mati tetap terdaftar; GetService/GetController ke situ akan error")
		table.insert(lines, '  dengan pesan yang menyebut fasenya, bukan "tidak ditemukan".')

		warn(table.concat(lines, "\n"))
	end

	return { Ok = failed == 0, Entries = entries, FailedCount = failed }
end

return Boot
