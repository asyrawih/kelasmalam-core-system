--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Core = require(ReplicatedStorage.Core)

-- Net di-require duluan supaya namespace ByteNet sudah terbentuk dan
-- tereplikasi sebelum client pertama menyentuhnya. Lihat Shared/Net.luau.
require(ReplicatedStorage.Shared.Net)

Core.Load(script.Modules)
Core.Start()
