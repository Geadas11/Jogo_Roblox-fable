--!strict
-- Single player / multiplayer, as chosen in the main menu.
--
--   Single player   play alone: the player is teleported to a private (reserved) server
--                   of their own. Nobody can join a reserved server without its code, so
--                   the night is theirs.
--   Multiplayer     rooms. A player creates one (name, public or private with a
--                   password), it shows in the list of every player in this server, and
--                   others join it (up to GameConfig.RoomSize). The host presses START and
--                   everyone in the room goes to a reserved server of their own
--                   (teleport data Mode = "Room"), where they wake up at the table
--                   together.
--
-- Teleports only work in a published game. In Studio, or when the player is already
-- alone here, they simply keep playing in this server.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TeleportService = game:GetService("TeleportService")
local TextService = game:GetService("TextService")

local Shared = ReplicatedStorage.Shared
local GameConfig = require(Shared.Config.GameConfig)
local Log = require(Shared.Util.Log)
local Net = require(script.Parent.Parent.Net)

local log = Log.new("Match")

local MatchService = {}

-- Players with a teleport already on its way.
local leaving: { [Player]: boolean } = {}

local function tell(player: Player, text: string)
	Net.FireClient(player, "Notify", text, "Info")
end

-- Moves one player to a reserved server of their own. Returns whether it started.
function MatchService.PlaySolo(player: Player): boolean
	if leaving[player] then
		return false
	end
	if #Players:GetPlayers() <= 1 then
		-- Already alone: this server is their single-player game.
		return true
	end
	if RunService:IsStudio() then
		tell(player, "Single player needs the published game; playing in this server instead.")
		return false
	end
	leaving[player] = true
	local ok, message = pcall(function()
		local options = Instance.new("TeleportOptions")
		options.ShouldReserveServer = true
		options:SetTeleportData({ Mode = "Solo" })
		TeleportService:TeleportAsync(game.PlaceId, { player }, options)
	end)
	if not ok then
		leaving[player] = nil
		log:Warn("Solo teleport for %s failed: %s", player.Name, tostring(message))
		tell(player, "Could not start a private game. Playing in this server instead.")
		return false
	end
	tell(player, "Taking you to your own store...")
	return true
end

-- Rooms ---------------------------------------------------------------------------------------

type Room = {
	Id: number,
	Name: string,
	Private: boolean,
	Password: string,
	Host: Player,
	Members: { Player },
	Starting: boolean,
}

local rooms: { [number]: Room } = {}
local roomOf: { [Player]: Room } = {}
local nextId = 0

local function trim(text: string): string
	return (string.gsub(text, "^%s*(.-)%s*$", "%1"))
end

-- Room names are seen by everyone, so they go through Roblox's text filter. If the
-- filter cannot be reached the room simply gets a plain name.
local function filterName(name: string, host: Player): string
	local ok, result = pcall(function()
		local filtered = TextService:FilterStringAsync(name, host.UserId)
		return filtered:GetNonChatStringForBroadcastAsync()
	end)
	if ok and type(result) == "string" and result ~= "" then
		return result
	end
	return host.DisplayName .. "'s store"
end

local function broadcast(target: Player?)
	local list = {}
	for _, room in rooms do
		local members = {}
		for _, member in room.Members do
			table.insert(members, { UserId = member.UserId, Name = member.DisplayName })
		end
		table.insert(list, {
			Id = room.Id,
			Name = room.Name,
			Private = room.Private,
			Host = room.Host.UserId,
			Starting = room.Starting,
			Members = members,
		})
	end
	table.sort(list, function(a, b)
		return a.Id < b.Id
	end)
	if target then
		Net.FireClient(target, "Rooms", list)
	else
		Net.FireAllClients("Rooms", list)
	end
end

local function leave(player: Player)
	local room = roomOf[player]
	if not room then
		return
	end
	roomOf[player] = nil
	local index = table.find(room.Members, player)
	if index then
		table.remove(room.Members, index)
	end
	if #room.Members == 0 then
		rooms[room.Id] = nil
	elseif room.Host == player then
		room.Host = room.Members[1]
	end
end

function MatchService.CreateRoom(player: Player, name: string, private: boolean, password: string): string?
	name = trim(name)
	password = trim(password)
	if name == "" then
		return "Give the room a name."
	end
	if utf8.len(name) :: number > 24 then
		return "The name is too long (24 letters at most)."
	end
	if private and password == "" then
		return "A private room needs a password."
	end
	leave(player)
	nextId += 1
	local room: Room = {
		Id = nextId,
		Name = filterName(name, player),
		Private = private,
		Password = if private then password else "",
		Host = player,
		Members = { player },
		Starting = false,
	}
	rooms[room.Id] = room
	roomOf[player] = room
	broadcast()
	return nil
end

function MatchService.JoinRoom(player: Player, id: number, password: string): string?
	local room = rooms[id]
	if not room or room.Starting then
		return "That room is gone."
	end
	if roomOf[player] == room then
		return nil
	end
	if #room.Members >= GameConfig.RoomSize then
		return "That room is full."
	end
	if room.Private and trim(password) ~= room.Password then
		return "Wrong password."
	end
	leave(player)
	table.insert(room.Members, player)
	roomOf[player] = room
	broadcast()
	return nil
end

function MatchService.LeaveRoom(player: Player)
	leave(player)
	broadcast()
end

function MatchService.StartRoom(player: Player): string?
	local room = roomOf[player]
	if not room or room.Host ~= player then
		return "Only the host can start."
	end
	if room.Starting then
		return nil
	end
	local members = table.clone(room.Members)
	if RunService:IsStudio() then
		-- No reserved servers in Studio: the room plays in this server.
		for _, member in members do
			leave(member)
			Net.FireClient(member, "RoomStarted")
		end
		broadcast()
		return nil
	end
	room.Starting = true
	broadcast()
	local ok, message = pcall(function()
		local options = Instance.new("TeleportOptions")
		options.ShouldReserveServer = true
		options:SetTeleportData({ Mode = "Room", Count = #members })
		TeleportService:TeleportAsync(game.PlaceId, members, options)
	end)
	if not ok then
		room.Starting = false
		broadcast()
		log:Warn("Room teleport failed: %s", tostring(message))
		return "Could not start the game. Try again."
	end
	for _, member in members do
		leaving[member] = true
	end
	return nil
end

function MatchService.Init()
	Net.On("RequestSolo", function(player: Player)
		MatchService.LeaveRoom(player)
		MatchService.PlaySolo(player)
	end)
	Net.Handle("RoomCreate", MatchService.CreateRoom)
	Net.Handle("RoomJoin", MatchService.JoinRoom)
	Net.Handle("RoomStart", MatchService.StartRoom)
	Net.On("RoomLeave", function(player: Player)
		if roomOf[player] then
			MatchService.LeaveRoom(player)
		else
			broadcast(player)
		end
	end)
end

function MatchService.Start()
	Players.PlayerRemoving:Connect(function(player: Player)
		leaving[player] = nil
		if roomOf[player] then
			MatchService.LeaveRoom(player)
		end
	end)
	TeleportService.TeleportInitFailed:Connect(function(player: Player, _result, message: string)
		if leaving[player] then
			leaving[player] = nil
			log:Info("Teleport for %s failed: %s", player.Name, message)
			tell(player, "Could not start a private game. Playing in this server instead.")
		end
		local room = roomOf[player]
		if room and room.Starting then
			room.Starting = false
			MatchService.LeaveRoom(player)
		end
	end)
end

return MatchService
