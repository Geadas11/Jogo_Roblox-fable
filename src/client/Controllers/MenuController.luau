--!strict
-- What a player sees before playing, and the settings screen.
--
--   1. Warning       content warning (horror, flashing lights, sudden loud sounds).
--   2. Main menu     the store at night behind the title, the camera drifting slowly
--                    through it. SINGLE PLAYER / MULTIPLAYER / HOW TO PLAY / SETTINGS.
--   3. Settings      audio volumes, camera sensitivity, camera shake, reduced flashing.
--                    Also reachable during the game from the gear button (top right).
--
-- Single player asks the server for a private server of your own (MatchService);
-- MULTIPLAYER opens the rooms (UI/RoomsPage). A player who arrives in one of those
-- private servers (teleport data Mode "Solo" or "Room") goes straight into
-- the game; a room waits for the others so everyone wakes up together.
-- While the menu is up the HUD is hidden and the camera belongs to the menu.

local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TeleportService = game:GetService("TeleportService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local SettingsConfig = require(Shared.Config.SettingsConfig)
local SessionState = require(Shared.SessionState)
local Signal = require(Shared.Util.Signal)
local Net = require(script.Parent.Parent.Net)
local Settings = require(script.Parent.Parent.Settings)
local Theme = require(script.Parent.Parent.UI.Theme)
local RoomsPage = require(script.Parent.Parent.UI.RoomsPage)
local AudioConfig = require(Shared.Config.AudioConfig)
local AudioController = require(script.Parent.AudioController)
local HudController = require(script.Parent.HudController)
local WakeUpController = require(script.Parent.WakeUpController)

-- The menu's music: fades in under the warning, out when the night starts.
local menuMusic: Sound? = nil

local function musicTo(level: number, seconds: number)
	local music = menuMusic
	if not music then
		return
	end
	if level > 0 and not music.IsPlaying then
		music:Play()
	end
	local tween = TweenService:Create(music, TweenInfo.new(seconds), {
		Volume = AudioConfig.Sounds.MenuMusic.Volume * level,
	})
	tween:Play()
	if level <= 0 then
		tween.Completed:Once(function()
			music:Stop()
		end)
	end
end

local MenuController = {}

-- Fired once the player has chosen how to play and the menu is gone.
MenuController.Closed = Signal.new() :: Signal.Signal<()>

local gui: ScreenGui
local warningPage: Frame
local menuPage: Frame
local helpPage: Frame
local settingsPage: Frame
local roomsPage: Frame
local fade: Frame
-- The SETTINGS button in the corner during play.
local gearButton: TextButton
local inMenu = false
local cameraThread: thread? = nil
-- The background camera move currently playing.
local menuTween: Tween? = nil

-- Slow camera moves through the store for the menu background: from, to, look at.
local SHOTS = {
	{ Vector3.new(20, 8.2, 64), Vector3.new(20, 7.2, 50), Vector3.new(20, 4, 0) },
	{ Vector3.new(-23, 5.6, 44), Vector3.new(-23, 5.6, 12), Vector3.new(-23, 4, -30) },
	{ Vector3.new(60, 6.5, -22), Vector3.new(30, 6.5, -22), Vector3.new(-20, 4, -22) },
	{ Vector3.new(-82, 8, -42), Vector3.new(-50, 8, -46), Vector3.new(-10, 3, -62) },
}
local SHOT_SECONDS = 14

-- Building blocks -------------------------------------------------------------------------------

local function page(name: string): Frame
	return Theme.create("Frame", {
		Name = name,
		Size = UDim2.new(1, 0, 1, 0),
		BackgroundTransparency = 1,
		Visible = false,
		-- Above the fade, which only darkens the 3D view between camera shots.
		ZIndex = 2,
		Parent = gui,
	}, {
		-- Pages open with a small push towards you (see show).
		Theme.create("UIScale", { Name = "Pop" }),
	}) :: Frame
end

-- Darkens the game behind a page opened during play (settings, help).
local function backdrop(target: Frame)
	Theme.create("Frame", {
		Name = "Backdrop",
		Size = UDim2.new(1, 0, 1, 0),
		BackgroundColor3 = Color3.new(0, 0, 0),
		BackgroundTransparency = 0.35,
		BorderSizePixel = 0,
		ZIndex = 0,
		Parent = target,
	}, {
		-- Darker at the edges.
		Theme.create("UIGradient", {
			Transparency = NumberSequence.new({
				NumberSequenceKeypoint.new(0, 0),
				NumberSequenceKeypoint.new(0.5, 0.5),
				NumberSequenceKeypoint.new(1, 0),
			}),
		}),
	})
end

local function menuButton(text: string, order: number, parent: Instance, onClick: () -> ()): TextButton
	local button = Theme.create("TextButton", {
		Name = string.gsub(text, "%s", ""),
		Size = UDim2.new(1, 0, 0, 46),
		BackgroundColor3 = Theme.Colors.Text,
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		AutoButtonColor = false,
		FontFace = Theme.Fonts.Title,
		TextColor3 = Theme.Colors.TextDim,
		TextSize = 22,
		TextXAlignment = Enum.TextXAlignment.Left,
		Text = text,
		LayoutOrder = order,
		Parent = parent,
	}) :: TextButton
	local padding = Theme.create("UIPadding", { PaddingLeft = UDim.new(0, 14), Parent = button }) :: UIPadding
	-- A blood-red bar that grows down the left edge of the selected entry.
	local bar = Theme.create("Frame", {
		Name = "Bar",
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0, -14, 0.5, 0),
		Size = UDim2.new(0, 3, 0, 0),
		BackgroundColor3 = Theme.Colors.Accent,
		BorderSizePixel = 0,
		Parent = button,
	}) :: Frame
	-- Hover: the line lights up, slides right and stutters once, like a bad bulb.
	local function highlight(on: boolean)
		local info = TweenInfo.new(0.18, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
		TweenService:Create(button, info, {
			TextColor3 = if on then Theme.Colors.Text else Theme.Colors.TextDim,
			BackgroundTransparency = if on then 0.92 else 1,
		}):Play()
		TweenService:Create(padding, info, { PaddingLeft = UDim.new(0, if on then 26 else 14) }):Play()
		TweenService:Create(bar, info, { Size = UDim2.new(0, 3, if on then 0.7 else 0, 0) }):Play()
	end
	button.MouseEnter:Connect(function()
		highlight(true)
		task.spawn(function()
			button.TextTransparency = 0.7
			task.wait(0.05)
			button.TextTransparency = 0
			task.wait(0.06)
			button.TextTransparency = 0.4
			task.wait(0.03)
			button.TextTransparency = 0
		end)
	end)
	button.MouseLeave:Connect(function()
		highlight(false)
	end)
	button.Activated:Connect(onClick)
	return button
end

local function smallButton(text: string, properties: { [string]: any }, onClick: () -> ()): TextButton
	local defaults: { [string]: any } = {
		BackgroundColor3 = Theme.Colors.Panel,
		BackgroundTransparency = 0.15,
		BorderSizePixel = 0,
		FontFace = Theme.Fonts.Title,
		TextColor3 = Theme.Colors.Text,
		TextSize = 16,
		Text = text,
	}
	for key, value in properties do
		defaults[key] = value
	end
	local button = Theme.create("TextButton", defaults, {
		Theme.create("UICorner", { CornerRadius = UDim.new(0, 6) }),
	}) :: TextButton
	Theme.hover(button)
	button.Activated:Connect(onClick)
	return button
end

local function show(target: Frame?)
	for _, frame in { warningPage, menuPage, helpPage, settingsPage, roomsPage } do
		local opening = frame == target and not frame.Visible
		frame.Visible = frame == target
		local pop = frame:FindFirstChild("Pop")
		if opening and pop and pop:IsA("UIScale") then
			pop.Scale = 0.94
			TweenService:Create(pop, TweenInfo.new(0.28, Enum.EasingStyle.Back, Enum.EasingDirection.Out), {
				Scale = 1,
			}):Play()
		end
	end
end

local fadeTween: Tween? = nil

local function fadeTo(transparency: number, seconds: number)
	local tween = TweenService:Create(fade, TweenInfo.new(seconds), { BackgroundTransparency = transparency })
	fadeTween = tween
	tween:Play()
	task.wait(seconds)
end

-- Background camera -----------------------------------------------------------------------------

local function startCamera()
	local camera = Workspace.CurrentCamera
	if not camera or cameraThread then
		return
	end
	-- Other controllers hand the camera back to the player when their character spawns;
	-- while the menu is up it stays ours.
	local hold: RBXScriptConnection
	hold = RunService.RenderStepped:Connect(function()
		if not inMenu then
			hold:Disconnect()
		elseif camera.CameraType ~= Enum.CameraType.Scriptable then
			camera.CameraType = Enum.CameraType.Scriptable
		end
	end)
	cameraThread = task.spawn(function()
		local index = 1
		while inMenu do
			local shot = SHOTS[index]
			camera.CameraType = Enum.CameraType.Scriptable
			camera.CFrame = CFrame.lookAt(shot[1], shot[3])
			local tween = TweenService:Create(
				camera,
				TweenInfo.new(SHOT_SECONDS, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut),
				{ CFrame = CFrame.lookAt(shot[2], shot[3]) }
			)
			menuTween = tween
			tween:Play()
			fadeTo(1, 1.2)
			task.wait(SHOT_SECONDS - 2.4)
			if not inMenu then
				break
			end
			fadeTo(0, 1.2)
			index = index % #SHOTS + 1
		end
		cameraThread = nil
	end)
end

-- Settings ----------------------------------------------------------------------------------------

local function slider(setting: SettingsConfig.Setting, parent: Instance, order: number)
	local row = Theme.create("Frame", {
		Name = setting.Key,
		Size = UDim2.new(1, 0, 0, 44),
		BackgroundTransparency = 1,
		LayoutOrder = order,
		Parent = parent,
	}) :: Frame
	Theme.label({
		Name = "Label",
		Size = UDim2.new(0.42, 0, 1, 0),
		TextXAlignment = Enum.TextXAlignment.Left,
		TextSize = 16,
		Text = setting.Label,
		Parent = row,
	})
	local valueLabel = Theme.label({
		Name = "Value",
		AnchorPoint = Vector2.new(1, 0),
		-- Clear of the list's scroll bar.
		Position = UDim2.new(1, -14, 0, 0),
		Size = UDim2.new(0, 48, 1, 0),
		TextXAlignment = Enum.TextXAlignment.Right,
		FontFace = Theme.Fonts.Clock,
		TextSize = 15,
		TextColor3 = Theme.Colors.TextDim,
		Text = "",
		Parent = row,
	})
	local fill = Theme.create("Frame", {
		Name = "Fill",
		Size = UDim2.new(0, 0, 1, 0),
		BackgroundColor3 = Theme.Colors.Text,
		BorderSizePixel = 0,
	}, { Theme.create("UICorner", { CornerRadius = UDim.new(1, 0) }) }) :: Frame
	local knob = Theme.create("Frame", {
		Name = "Knob",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.new(0, 0, 0.5, 0),
		Size = UDim2.new(0, 16, 0, 16),
		BackgroundColor3 = Theme.Colors.Text,
		BorderSizePixel = 0,
		ZIndex = 2,
	}, { Theme.create("UICorner", { CornerRadius = UDim.new(1, 0) }) }) :: Frame
	-- The visible bar is thin; the button around it is tall, so it is easy to grab with a
	-- mouse or a finger.
	local bar = Theme.create("Frame", {
		Name = "Bar",
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0, 0, 0.5, 0),
		Size = UDim2.new(1, 0, 0, 6),
		BackgroundColor3 = Theme.Colors.Background,
		BackgroundTransparency = 0.1,
		BorderSizePixel = 0,
	}, { Theme.create("UICorner", { CornerRadius = UDim.new(1, 0) }), fill }) :: Frame
	local track = Theme.create("TextButton", {
		Name = "Track",
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0.44, 0, 0.5, 0),
		Size = UDim2.new(0.56, -76, 0, 30),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		AutoButtonColor = false,
		Text = "",
		Parent = row,
	}, { bar, knob }) :: TextButton

	local function draw(value: number)
		fill.Size = UDim2.new(value, 0, 1, 0)
		knob.Position = UDim2.new(value, 0, 0.5, 0)
		valueLabel.Text = string.format("%d%%", math.round(value * 100))
	end
	local function setFromX(x: number)
		local width = track.AbsoluteSize.X
		if width <= 0 then
			return
		end
		local value = math.clamp((x - track.AbsolutePosition.X) / width, 0, 1)
		-- Steps of 5%, so it is easy to land on a value.
		value = math.round(value * 20) / 20
		Settings.Set(setting.Key, value)
		draw(value)
	end

	local dragging = false
	track.InputBegan:Connect(function(input: InputObject)
		if
			input.UserInputType == Enum.UserInputType.MouseButton1
			or input.UserInputType == Enum.UserInputType.Touch
		then
			dragging = true
			setFromX(input.Position.X)
		end
	end)
	UserInputService.InputChanged:Connect(function(input: InputObject)
		if
			dragging
			and (
				input.UserInputType == Enum.UserInputType.MouseMovement
				or input.UserInputType == Enum.UserInputType.Touch
			)
		then
			setFromX(input.Position.X)
		end
	end)
	UserInputService.InputEnded:Connect(function(input: InputObject)
		if
			input.UserInputType == Enum.UserInputType.MouseButton1
			or input.UserInputType == Enum.UserInputType.Touch
		then
			dragging = false
		end
	end)
	Settings.Changed:Connect(function(key: string, value: number)
		if key == setting.Key then
			draw(value)
		end
	end)
	draw(Settings.Get(setting.Key))
end

local function toggle(setting: SettingsConfig.Setting, parent: Instance, order: number)
	local row = Theme.create("Frame", {
		Name = setting.Key,
		Size = UDim2.new(1, 0, 0, 44),
		BackgroundTransparency = 1,
		LayoutOrder = order,
		Parent = parent,
	}) :: Frame
	Theme.label({
		Name = "Label",
		Size = UDim2.new(0.7, 0, 1, 0),
		TextXAlignment = Enum.TextXAlignment.Left,
		TextSize = 16,
		Text = setting.Label,
		Parent = row,
	})
	local button: TextButton
	local function draw(value: number)
		local on = value >= 0.5
		button.Text = if on then "ON" else "OFF"
		button.BackgroundColor3 = if on then Theme.Colors.Text else Theme.Colors.Background
		button.TextColor3 = if on then Theme.Colors.Background else Theme.Colors.TextDim
	end
	button = smallButton("", {
		Name = "Toggle",
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, 0, 0.5, 0),
		Size = UDim2.new(0, 70, 0, 30),
		TextSize = 14,
		Parent = row,
	}, function()
		local value = if Settings.Get(setting.Key) >= 0.5 then 0 else 1
		Settings.Set(setting.Key, value)
		draw(value)
	end)
	Settings.Changed:Connect(function(key: string, value: number)
		if key == setting.Key then
			draw(value)
		end
	end)
	draw(Settings.Get(setting.Key))
end

local closeSettings: () -> () = function() end

local function buildSettings()
	settingsPage = page("Settings")
	backdrop(settingsPage)
	settingsPage.ZIndex = 5
	local panel = Theme.panel({
		Name = "Panel",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.new(0.5, 0, 0.5, 0),
		Size = UDim2.new(0, 520, 0.82, 0),
		BackgroundTransparency = 0.06,
		Parent = settingsPage,
	}, {
		Theme.create(
			"UISizeConstraint",
			{ MaxSize = Vector2.new(560, 640), MinSize = Vector2.new(300, 260) }
		),
	})
	Theme.label({
		Name = "Title",
		Position = UDim2.new(0, 24, 0, 16),
		Size = UDim2.new(1, -48, 0, 34),
		TextXAlignment = Enum.TextXAlignment.Left,
		FontFace = Theme.Fonts.Title,
		TextSize = 26,
		Text = "SETTINGS",
		Parent = panel,
	})
	local list = Theme.create("ScrollingFrame", {
		Name = "List",
		Position = UDim2.new(0, 24, 0, 60),
		Size = UDim2.new(1, -48, 1, -126),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ScrollBarThickness = 4,
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		CanvasSize = UDim2.new(0, 0, 0, 0),
		Parent = panel,
	}, {
		Theme.create("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 2) }),
	})
	local order = 0
	local section = ""
	for _, setting in SettingsConfig.List do
		if setting.Section ~= section then
			section = setting.Section
			order += 1
			Theme.label({
				Name = "Section",
				Size = UDim2.new(1, 0, 0, 32),
				TextXAlignment = Enum.TextXAlignment.Left,
				TextYAlignment = Enum.TextYAlignment.Bottom,
				FontFace = Theme.Fonts.Title,
				TextSize = 13,
				TextColor3 = Theme.Colors.Accent,
				Text = section,
				LayoutOrder = order,
				Parent = list,
			})
		end
		order += 1
		if setting.Kind == "Slider" then
			slider(setting, list, order)
		else
			toggle(setting, list, order)
		end
	end
	smallButton("DONE", {
		Name = "Done",
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -16),
		Size = UDim2.new(0, 160, 0, 40),
		Parent = panel,
	}, function()
		closeSettings()
	end)
end

-- Pages -------------------------------------------------------------------------------------------

-- The warning shows on its own and moves on: it fades in, stays long enough to read
-- (about 6.5 seconds in all), fades out, and the menu comes up. No button to skip it.
local WARNING_FADE = 1.2
local WARNING_HOLD = 4.3
local warningTexts: { TextLabel } = {}

local function buildWarning()
	warningPage = page("Warning")
	Theme.create("Frame", {
		Name = "Back",
		Size = UDim2.new(1, 0, 1, 0),
		BackgroundColor3 = Color3.new(0, 0, 0),
		BorderSizePixel = 0,
		Parent = warningPage,
	})
	local box = Theme.create("Frame", {
		Name = "Box",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.new(0.5, 0, 0.5, 0),
		Size = UDim2.new(0.9, 0, 0, 330),
		BackgroundTransparency = 1,
		Parent = warningPage,
	}, {
		Theme.create("UISizeConstraint", { MaxSize = Vector2.new(620, 400) }),
		Theme.create("UIListLayout", {
			SortOrder = Enum.SortOrder.LayoutOrder,
			HorizontalAlignment = Enum.HorizontalAlignment.Center,
			Padding = UDim.new(0, 14),
		}),
	})
	local title = Theme.label({
		Name = "Title",
		Size = UDim2.new(1, 0, 0, 40),
		FontFace = Theme.Fonts.Title,
		TextSize = 30,
		TextColor3 = Theme.Colors.Accent,
		TextTransparency = 1,
		Text = "WARNING",
		LayoutOrder = 1,
		Parent = box,
	}) :: TextLabel
	local body = Theme.label({
		Name = "Body",
		Size = UDim2.new(1, 0, 0, 150),
		TextSize = 18,
		TextColor3 = Theme.Colors.Text,
		TextTransparency = 1,
		Text = "This game contains horror themes, dark environments, sudden loud sounds and "
			.. "flashing lights that may not be suitable for players with photosensitive "
			.. "epilepsy.\n\nFlashing can be reduced in Settings.\nHeadphones are recommended.",
		LayoutOrder = 2,
		Parent = box,
	}) :: TextLabel
	warningTexts = { title, body }
end

-- Fades the warning in, holds it, fades it out, then calls `after`.
local function playWarning(after: () -> ())
	task.spawn(function()
		local info = TweenInfo.new(WARNING_FADE, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut)
		for _, text in warningTexts do
			TweenService:Create(text, info, { TextTransparency = 0 }):Play()
		end
		task.wait(WARNING_FADE + WARNING_HOLD)
		for _, text in warningTexts do
			TweenService:Create(text, info, { TextTransparency = 1 }):Play()
		end
		task.wait(WARNING_FADE + 0.3)
		-- Someone may have chosen a mode in the meantime (tests, a teleport arrival).
		if inMenu and warningPage.Visible then
			after()
		end
	end)
end

local function buildMenu(onSolo: () -> (), onMulti: () -> (), onHelp: () -> (), onSettings: () -> ())
	menuPage = page("Menu")
	-- Darkens the left side so the title reads over the store.
	Theme.create("Frame", {
		Name = "Shade",
		Size = UDim2.new(0.6, 0, 1, 0),
		BackgroundColor3 = Color3.new(0, 0, 0),
		BorderSizePixel = 0,
		Parent = menuPage,
	}, {
		Theme.create("UIGradient", {
			Transparency = NumberSequence.new({
				NumberSequenceKeypoint.new(0, 0.15),
				NumberSequenceKeypoint.new(1, 1),
			}),
		}),
	})
	-- A heavy vignette: the corners of the screen sink into black.
	for _, rotation in { 90, -90 } do
		Theme.create("Frame", {
			Name = "Vignette",
			Size = UDim2.new(1, 0, 1, 0),
			BackgroundColor3 = Color3.new(0, 0, 0),
			BorderSizePixel = 0,
			Parent = menuPage,
		}, {
			Theme.create("UIGradient", {
				Rotation = rotation,
				Transparency = NumberSequence.new({
					NumberSequenceKeypoint.new(0, 0.2),
					NumberSequenceKeypoint.new(0.3, 1),
					NumberSequenceKeypoint.new(1, 1),
				}),
			}),
		})
	end
	local column = Theme.create("Frame", {
		Name = "Column",
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0, 70, 0.5, 0),
		Size = UDim2.new(0, 360, 0, 460),
		BackgroundTransparency = 1,
		Parent = menuPage,
	}, {
		Theme.create("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 4) }),
		Theme.create("UISizeConstraint", { MaxSize = Vector2.new(360, 460) }),
	})
	Theme.label({
		Name = "Title",
		Size = UDim2.new(1, 0, 0, 58),
		TextXAlignment = Enum.TextXAlignment.Left,
		FontFace = Theme.Fonts.Title,
		TextSize = 52,
		TextWrapped = false,
		Text = "NIGHT SHIFT",
		LayoutOrder = 1,
		Parent = column,
	})
	Theme.label({
		Name = "Subtitle",
		Size = UDim2.new(1, 0, 0, 34),
		TextXAlignment = Enum.TextXAlignment.Left,
		FontFace = Theme.Fonts.Clock,
		TextSize = 22,
		TextColor3 = Theme.Colors.Accent,
		Text = "S U P E R M A R K E T",
		LayoutOrder = 2,
		Parent = column,
	})
	Theme.create("Frame", {
		Name = "Gap",
		Size = UDim2.new(1, 0, 0, 40),
		BackgroundTransparency = 1,
		LayoutOrder = 3,
		Parent = column,
	})
	menuButton("SINGLE PLAYER", 4, column, onSolo)
	menuButton("MULTIPLAYER", 5, column, onMulti)
	menuButton("HOW TO PLAY", 6, column, onHelp)
	menuButton("SETTINGS", 7, column, onSettings)
	Theme.label({
		Name = "Note",
		AnchorPoint = Vector2.new(1, 1),
		Position = UDim2.new(1, -24, 1, -18),
		Size = UDim2.new(0, 420, 0, 18),
		TextXAlignment = Enum.TextXAlignment.Right,
		TextSize = 12,
		TextColor3 = Theme.Colors.TextDim,
		Text = "Multiplayer: rooms of up to 4 employees",
		Parent = menuPage,
	})
end

local function buildHelp(onBack: () -> ())
	helpPage = page("Help")
	backdrop(helpPage)
	local panel = Theme.panel({
		Name = "Panel",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.new(0.5, 0, 0.5, 0),
		Size = UDim2.new(0.9, 0, 0, 440),
		BackgroundTransparency = 0.06,
		Parent = helpPage,
	}, {
		Theme.create("UISizeConstraint", { MaxSize = Vector2.new(620, 460) }),
	})
	Theme.label({
		Name = "Title",
		Position = UDim2.new(0, 24, 0, 16),
		Size = UDim2.new(1, -48, 0, 34),
		TextXAlignment = Enum.TextXAlignment.Left,
		FontFace = Theme.Fonts.Title,
		TextSize = 26,
		Text = "HOW TO PLAY",
		Parent = panel,
	})
	Theme.label({
		Name = "Body",
		Position = UDim2.new(0, 24, 0, 60),
		Size = UDim2.new(1, -48, 1, -130),
		TextXAlignment = Enum.TextXAlignment.Left,
		TextYAlignment = Enum.TextYAlignment.Top,
		TextSize = 16,
		LineHeight = 1.25,
		Text = "You work the night shift, from 12 AM to 6 AM. Clock in at the time clock in "
			.. "the employee room to begin.\n\n"
			.. "Do the jobs on your list: restock, mop, take out the trash, check the "
			.. "coolers. Keep the power on.\n\n"
			.. "Something else is in the store after 3 AM. Walk - running is loud. Hide in "
			.. "lockers, but not for too long.\n\n"
			.. "E  interact      G  drop      F  flashlight      SHIFT  run      SPACE  leave a hiding spot",
		Parent = panel,
	})
	smallButton("BACK", {
		Name = "Back",
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -16),
		Size = UDim2.new(0, 160, 0, 40),
		Parent = panel,
	}, onBack)
end

-- Flow ---------------------------------------------------------------------------------------------

local function closeMenu()
	if not inMenu then
		return
	end
	inMenu = false
	ProximityPromptService.Enabled = true
	if menuTween then
		menuTween:Cancel()
		menuTween = nil
	end
	if cameraThread then
		pcall(task.cancel, cameraThread)
		cameraThread = nil
	end
	if fadeTween then
		fadeTween:Cancel()
		fadeTween = nil
	end
	musicTo(0, 2.5)
	task.spawn(function()
		-- Straight to black, then wake up at the table (WakeUpController draws its own
		-- eyelids over the view).
		fade.BackgroundTransparency = 0
		show(nil)
		task.wait(0.15)
		fade.BackgroundTransparency = 1
		WakeUpController.Play()
		HudController.GetScreen().Enabled = true
		gearButton.Visible = true
		MenuController.Closed:Fire()
	end)
end

-- Teleport data from MatchService when this is a private server: Mode "Solo" or
-- "Room" (with Count, how many employees are coming).
local function arrival(): { Mode: string, Count: number? }?
	local ok, data = pcall(function()
		return TeleportService:GetLocalPlayerTeleportData()
	end)
	if ok and type(data) == "table" and (data.Mode == "Solo" or data.Mode == "Room") then
		return data
	end
	return nil
end

function MenuController.IsOpen(): boolean
	return inMenu
end

-- SINGLE PLAYER, or play right here with whoever is in this server ("Multiplayer",
-- skipping the rooms). For tests and debugging.
function MenuController.Choose(mode: "Solo" | "Multiplayer")
	if not inMenu then
		return
	end
	if mode == "Solo" then
		Net.FireServer("RequestSolo")
	end
	closeMenu()
end

function MenuController.Init()
	gui = Theme.create("ScreenGui", {
		Name = "Menu",
		ResetOnSpawn = false,
		IgnoreGuiInset = true,
		DisplayOrder = 50,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
	}) :: ScreenGui

	buildWarning()
	roomsPage = page("Rooms")
	local openRooms = RoomsPage.Build(roomsPage, function()
		show(menuPage)
	end, closeMenu)
	local status = Theme.label({
		Name = "Status",
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.new(0, 84, 1, -40),
		Size = UDim2.new(0, 420, 0, 22),
		TextXAlignment = Enum.TextXAlignment.Left,
		TextSize = 16,
		TextColor3 = Theme.Colors.Warning,
		Text = "",
	})
	local opening = false
	buildMenu(function()
		if not SessionState.Get("Lobby") then
			-- Studio: play right here.
			Net.FireServer("RequestSolo")
			closeMenu()
			return
		end
		-- A lobby: the game is on its way in a server of its own; the menu stays up until
		-- the teleport takes the player there.
		if opening then
			return
		end
		opening = true
		status.Text = "Opening your store..."
		Net.FireServer("RequestSolo")
		task.delay(20, function()
			if inMenu and opening then
				opening = false
				status.Text = "Could not open your store. Try again."
			end
		end)
	end, function()
		show(roomsPage)
		openRooms()
	end, function()
		show(helpPage)
	end, function()
		show(settingsPage)
	end)
	status.Parent = menuPage
	buildHelp(function()
		show(menuPage)
	end)
	buildSettings()

	fade = Theme.create("Frame", {
		Name = "Fade",
		Size = UDim2.new(1, 0, 1, 0),
		BackgroundColor3 = Color3.new(0, 0, 0),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ZIndex = 1,
		Active = false,
		Parent = gui,
	}) :: Frame

	local function toggleSettings()
		if not inMenu then
			show(if settingsPage.Visible then nil else settingsPage)
		end
	end
	gearButton = smallButton(if UserInputService.TouchEnabled then "SETTINGS" else "SETTINGS  [P]", {
		Name = "Gear",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -14, 0, 70),
		Size = UDim2.new(0, 120, 0, 30),
		TextSize = 12,
		BackgroundTransparency = 0.35,
		Visible = false,
		Parent = gui,
	}, toggleSettings)
	UserInputService.InputBegan:Connect(function(input: InputObject)
		local typing = UserInputService:GetFocusedTextBox() ~= nil
		if not typing and input.KeyCode == Enum.KeyCode.P and gearButton.Visible then
			toggleSettings()
		end
	end)

	closeSettings = function()
		show(if inMenu then menuPage else nil)
	end

	-- Camera sensitivity: the slider's middle (0.5) is Roblox's normal speed.
	local function applySensitivity()
		UserInputService.MouseDeltaSensitivity = 0.2 + Settings.Get("Sensitivity") * 1.6
	end
	Settings.Changed:Connect(function(key: string)
		if key == "Sensitivity" then
			applySensitivity()
		end
	end)
	applySensitivity()

	gui.Parent = Players.LocalPlayer:WaitForChild("PlayerGui")
end

local frozen = false

-- Roblox's movement controls (PlayerModule), or nil where there are none (tests).
local function playerControls(): any
	local scripts = Players.LocalPlayer:FindFirstChild("PlayerScripts")
	local module = scripts and scripts:FindFirstChild("PlayerModule")
	if not module then
		return nil
	end
	local ok, controls = pcall(function()
		return (require(module :: ModuleScript) :: any):GetControls()
	end)
	return if ok then controls else nil
end

function MenuController.Start()
	-- While playing, Roblox's mouse cursor is hidden: the dot in the middle of the screen
	-- is all you aim with. It comes back whenever a menu needs clicking.
	-- The one place that decides about the mouse. A screen with buttons open (the menu,
	-- settings, help, the security cameras: "UsingScreen") shows the cursor and lets the
	-- mouse move freely; otherwise the cursor is hidden and CameraController keeps it
	-- locked in the middle for first person. (No button uses GuiButton.Modal: a Modal
	-- button left inside a hidden page can keep the mouse free for good.)
	RunService:BindToRenderStep("NSSCursor", Enum.RenderPriority.Camera.Value + 2, function()
		local needsCursor = inMenu
			or settingsPage.Visible
			or helpPage.Visible
			or Players.LocalPlayer:GetAttribute("UsingScreen") == true
		if UserInputService.MouseIconEnabled ~= needsCursor then
			UserInputService.MouseIconEnabled = needsCursor
		end
		if needsCursor and UserInputService.MouseBehavior ~= Enum.MouseBehavior.Default then
			UserInputService.MouseBehavior = Enum.MouseBehavior.Default
		end
		-- Settings / help open during play: you stand still (the night goes on).
		local paused = not inMenu and (settingsPage.Visible or helpPage.Visible)
		if paused ~= frozen then
			frozen = paused
			local controls = playerControls()
			if controls then
				if paused then
					controls:Disable()
				else
					controls:Enable()
				end
			end
		end
	end)
	local arrived = arrival()
	if arrived then
		-- Chose single player or started a room in another server: straight to waking up.
		HudController.GetScreen().Enabled = false
		task.spawn(function()
			-- A room waits (in the dark) for everyone, so they all wake up together.
			local count = arrived.Count or 1
			local deadline = os.clock() + 15
			fade.BackgroundTransparency = 0
			while #Players:GetPlayers() < count and os.clock() < deadline do
				task.wait(0.25)
			end
			fade.BackgroundTransparency = 1
			WakeUpController.Play()
			HudController.GetScreen().Enabled = true
			gearButton.Visible = true
		end)
		return
	end
	inMenu = true
	-- No "Clock in" or other prompts floating over the menu.
	ProximityPromptService.Enabled = false
	HudController.GetScreen().Enabled = false
	fade.BackgroundTransparency = 0
	show(warningPage)
	-- The camera starts moving when the menu comes up, so the first shot is seen whole.
	playWarning(function()
		show(menuPage)
		startCamera()
	end)
	menuMusic = AudioController.Loop("MenuMusic")
	musicTo(1, 4)

	-- The title stutters now and then, like a sign with a bad contact.
	-- Now and then the store's lights behind the menu stutter and almost go out.
	task.spawn(function()
		while inMenu do
			task.wait(9 + math.random() * 14)
			if not inMenu or warningPage.Visible then
				continue
			end
			for _ = 1, math.random(2, 4) do
				fade.BackgroundTransparency = 0.15 + math.random() * 0.3
				task.wait(0.04 + math.random() * 0.08)
				fade.BackgroundTransparency = 1
				task.wait(0.05 + math.random() * 0.15)
			end
		end
	end)

	local title = menuPage:FindFirstChild("Column") and (menuPage :: any).Column:FindFirstChild("Title")
	if title and title:IsA("TextLabel") then
		task.spawn(function()
			while inMenu do
				task.wait(2 + math.random() * 5)
				for _ = 1, math.random(2, 5) do
					if not inMenu then
						break
					end
					title.TextTransparency = 0.55 + math.random() * 0.4
					task.wait(0.03 + math.random() * 0.07)
					title.TextTransparency = 0
					task.wait(0.04 + math.random() * 0.12)
				end
			end
		end)
	end
end

return MenuController
