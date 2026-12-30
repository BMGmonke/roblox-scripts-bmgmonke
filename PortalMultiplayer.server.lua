-- Place in ServerScriptService as PortalMultiplayer.server.lua
-- Validates and relays portal state packets between players running the matching LocalScript.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local remote = ReplicatedStorage:FindFirstChild("PortalMultiplayer")
if remote and not remote:IsA("RemoteEvent") then
	error("ReplicatedStorage.PortalMultiplayer exists but is not a RemoteEvent")
end
if not remote then
	remote = Instance.new("RemoteEvent")
	remote.Name = "PortalMultiplayer"
	remote.Parent = ReplicatedStorage
end

local WORDS = 31 * 8
local MIN_INTERVAL = 0.075
local lastSent = {}

Players.PlayerRemoving:Connect(function(player)
	lastSent[player] = nil
end)

remote.OnServerEvent:Connect(function(sender, packet)
	local now = os.clock()
	if now - (lastSent[sender] or 0) < MIN_INTERVAL then
		return
	end
	if typeof(packet) ~= "table" or #packet ~= WORDS then
		return
	end

	for i = 1, WORDS do
		local value = packet[i]
		if typeof(value) ~= "number" or value ~= value
			or value < 0 or value > 65535 or value % 1 ~= 0 then
			return
		end
	end

	lastSent[sender] = now
	for _, recipient in Players:GetPlayers() do
		if recipient ~= sender then
			remote:FireClient(recipient, sender, packet)
		end
	end
end)
