--!strict
-- Server entry point. The only Script on the server: everything else is a ModuleScript
-- started from here, so the boot order is explicit and the same on every run.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage.Shared
local GameConfig = require(Shared.Config.GameConfig)
local Loader = require(Shared.Util.Loader)
local Log = require(Shared.Util.Log)
local SessionState = require(Shared.SessionState)
local Net = require(script.Parent.Net)

-- Boot order. A new service must be added here or it will not run
-- (the Loader warns about modules that exist but are not listed).
local SERVICE_ORDER = {
	"CollisionService",
	"EnvironmentService",
	"PlayerManager",
	"SettingsService",
	"MatchService",
	"InteractionService",
	"DoorService",
	"SlidingDoorService",
	"CarryService",
	"ToolService",
	"ShiftManager",
	"GameManager",
	"NoiseService",
	"PowerManager",
	"ProductMeshService",
	"TaskManager",
	"DumpsterService",
	"GuideService",
	"RestroomService",
	"HidingService",
	"SurvivalService",
	"FlashlightService",
	"MonsterManager",
	"EventManager",
	"CustomerManager",
	"CameraService",
}

-- A lobby server (a public server of the published game) only shows the main menu:
-- the store is the menu's backdrop and nothing in it runs - no customers, no shift, no
-- monster, no characters. Games are played in reserved servers (MatchService), which
-- boot everything. Studio plays the whole game here, for testing.
local LOBBY_SERVICES = {
	"CollisionService",
	"EnvironmentService",
	"PlayerManager",
	"SettingsService",
	"MatchService",
	"ProductMeshService",
}

local function isLobby(): boolean
	if RunService:IsStudio() or game.PlaceId == 0 then
		return false
	end
	local ok, id = pcall(function()
		return game.PrivateServerId
	end)
	return ok and id == ""
end

local log = Log.new("Main")
local startedAt = os.clock()

-- Replicated objects first, so they exist before any client finishes loading.
SessionState.Start()
SessionState.Set("BuildVersion", GameConfig.BuildVersion)
Net.Start()

if isLobby() then
	SessionState.Set("Lobby", true)
	Players.CharacterAutoLoads = false
	local skipped = {}
	for _, name in SERVICE_ORDER do
		if not table.find(LOBBY_SERVICES, name) then
			table.insert(skipped, name)
		end
	end
	Loader.Run(script.Parent.Services, LOBBY_SERVICES, log, skipped)
	SERVICE_ORDER = LOBBY_SERVICES
	log:Info("Lobby server: menu only")
else
	Loader.Run(script.Parent.Services, SERVICE_ORDER, log)
end

log:Info(
	"Server ready (build %s, %d services, %d ms)",
	GameConfig.BuildVersion,
	#SERVICE_ORDER,
	math.round((os.clock() - startedAt) * 1000)
)
