--!strict

--[[
    Logging terstruktur + pemanggilan terlindungi.

    Semua output framework diawali [Bulungan/<Modul>] supaya gampang difilter di
    Output Studio, dan setiap error lifecycle selalu bawa traceback — ini yang
    hilang di Knit, di mana error KnitStart cuma nge-print apa adanya.
]]

local Types = require(script.Parent.Parent.Types)

local Log = {}

local loggerPrototype = {}
loggerPrototype.__index = loggerPrototype

function loggerPrototype.Info(self: any, message: string)
	print(`[{self._prefix}] {message}`)
end

function loggerPrototype.Warn(self: any, message: string)
	warn(`[{self._prefix}] {message}`)
end

function loggerPrototype.Error(self: any, message: string)
	warn(`[{self._prefix}] ERROR — {message}`)
end

--[[ Logger buat satu modul. `scope` biasanya nama service/controller. ]]
function Log.new(scope: string): Types.Logger
	return (setmetatable({ _prefix = `Bulungan/{scope}` }, loggerPrototype) :: any) :: Types.Logger
end

--[[ Logger buat framework sendiri, bukan milik modul mana pun. ]]
function Log.framework(side: string): Types.Logger
	return (setmetatable({ _prefix = `Bulungan/{side}` }, loggerPrototype) :: any) :: Types.Logger
end

--[[
    Menjalankan fn(argument) dan mengembalikan traceback kalau error, nil kalau
    sukses.

    Handler menulis ke upvalue, bukan ke nilai return: xpcall bikin Luau
    mengikat nilai kedua ke tipe return fn, yang untuk lifecycle itu kosong.
]]
function Log.protectedCall(fn: (any) -> (), argument: any): string?
	local trace: string?

	local function catch(err: any)
		trace = debug.traceback(tostring(err), 2)
	end

	if xpcall(fn, catch, argument) then
		return nil
	end

	return trace or "error tanpa traceback"
end

return Log
