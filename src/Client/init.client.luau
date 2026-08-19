--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Core = require(ReplicatedStorage.Core)

-- Net di-require duluan karena di client ini yield (nunggu namespace dari
-- server), sementara Core.Load()/:Init() nggak boleh yield. Lihat Shared/Net.luau.
require(ReplicatedStorage.Shared.Net)

Core.Load(script.Modules)
Core.Start()
