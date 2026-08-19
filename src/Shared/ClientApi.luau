--!strict

--[[
	Kontrak service dilihat dari sisi client.

	Kenapa ditulis tangan dan nggak diturunkan otomatis dari service-nya: bentuk
	di client memang BEDA. Method server `(self, player, itemId) -> boolean`
	muncul di client sebagai `(itemId) -> Promise`. Luau nggak punya mapped type,
	jadi transformasi itu nggak bisa disimpulkan — harus dinyatakan.

	Anggap file ini sebagai kontrak jaringan yang bisa dibaca dua sisi. Kalau
	tanda tangan di sini nggak cocok dengan service-nya, yang bohong file ini.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Types = require(ReplicatedStorage.Framework.Types)

export type InteractService = {
	--[[ Balikannya Promise<boolean>: true kalau server menerima interaksinya. ]]
	Interact: (position: Vector3) -> Types.Promise,
	Notify: Types.ClientSignal<number, string>,
}

export type PlayerService = {
	InteractCount: Types.ClientProperty<number>,
}

return {}
