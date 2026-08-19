--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Core = require(ReplicatedStorage.Core)

Core.Load(script.Modules)
Core.Start()
