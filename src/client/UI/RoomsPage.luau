--!strict
-- MULTIPLAYER in the main menu: the rooms of this server (MatchService).
--
--   List       every room: name, public / private, how many are in it, JOIN.
--   Create     name, PUBLIC / PRIVATE, password (private only).
--   Password   asked before joining a private room.
--   Room       the room you are in: its employees, START (host) and LEAVE.
--
-- Which view shows follows the server's list: being in a room there means the Room view.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local GameConfig = require(ReplicatedStorage:WaitForChild("Shared").Config.GameConfig)
local Net = require(script.Parent.Parent.Net)
local Theme = require(script.Parent.Theme)

type Member = { UserId: number, Name: string }
type RoomInfo = {
	Id: number,
	Name: string,
	Private: boolean,
	Host: number,
	Starting: boolean,
	Members: { Member },
}

local RoomsPage = {}

local function button(text: string, properties: { [string]: any }, onClick: () -> ()): TextButton
	local defaults: { [string]: any } = {
		BackgroundColor3 = Theme.Colors.Background,
		BackgroundTransparency = 0.1,
		BorderSizePixel = 0,
		AutoButtonColor = true,
		FontFace = Theme.Fonts.Title,
		TextColor3 = Theme.Colors.Text,
		TextSize = 16,
		Text = text,
	}
	for key, value in properties do
		defaults[key] = value
	end
	local result = Theme.create("TextButton", defaults, {
		Theme.create("UICorner", { CornerRadius = UDim.new(0, 4) }),
		Theme.create("UIStroke", {
			Color = Theme.Colors.Edge,
			Transparency = 0.3,
			ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
		}),
	}) :: TextButton
	Theme.hover(result)
	result.Activated:Connect(onClick)
	return result
end

local function textBox(placeholder: string, properties: { [string]: any }): TextBox
	local defaults: { [string]: any } = {
		BackgroundColor3 = Theme.Colors.Background,
		BackgroundTransparency = 0.05,
		BorderSizePixel = 0,
		ClearTextOnFocus = false,
		FontFace = Theme.Fonts.Body,
		TextColor3 = Theme.Colors.Text,
		PlaceholderColor3 = Theme.Colors.TextDim,
		PlaceholderText = placeholder,
		TextSize = 18,
		TextXAlignment = Enum.TextXAlignment.Left,
		Text = "",
	}
	for key, value in properties do
		defaults[key] = value
	end
	return Theme.create("TextBox", defaults, {
		Theme.create("UICorner", { CornerRadius = UDim.new(0, 4) }),
		Theme.create("UIPadding", { PaddingLeft = UDim.new(0, 10) }),
		Theme.create(
			"UIStroke",
			{ Color = Theme.Colors.Edge, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }
		),
	}) :: TextBox
end

local function view(name: string, parent: Instance): Frame
	return Theme.create("Frame", {
		Name = name,
		Position = UDim2.new(0, 24, 0, 84),
		Size = UDim2.new(1, -48, 1, -150),
		BackgroundTransparency = 1,
		Visible = false,
		Parent = parent,
	}) :: Frame
end

-- Builds the page inside `page` (a full-screen frame of the menu). `onBack` returns to
-- the main menu; `onPlay` closes the menu when the room plays in this server.
-- Returns `open`, to call whenever the page is shown.
function RoomsPage.Build(page: Frame, onBack: () -> (), onPlay: () -> ()): () -> ()
	local me = Players.LocalPlayer
	local rooms: { RoomInfo } = {}
	-- The private room waiting for its password.
	local pending: RoomInfo? = nil
	local creating = false
	local busy = false

	local panel = Theme.panel({
		Name = "Panel",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.new(0.5, 0, 0.5, 0),
		Size = UDim2.new(0.92, 0, 0.82, 0),
		BackgroundTransparency = 0.06,
		Parent = page,
	}, {
		Theme.create(
			"UISizeConstraint",
			{ MaxSize = Vector2.new(640, 520), MinSize = Vector2.new(300, 300) }
		),
	})
	local title = Theme.label({
		Name = "Title",
		Position = UDim2.new(0, 24, 0, 16),
		Size = UDim2.new(1, -48, 0, 34),
		TextXAlignment = Enum.TextXAlignment.Left,
		FontFace = Theme.Fonts.Title,
		TextSize = 26,
		Text = "MULTIPLAYER",
		Parent = panel,
	})
	local subtitle = Theme.label({
		Name = "Subtitle",
		Position = UDim2.new(0, 24, 0, 50),
		Size = UDim2.new(1, -48, 0, 22),
		TextXAlignment = Enum.TextXAlignment.Left,
		TextSize = 14,
		TextColor3 = Theme.Colors.TextDim,
		Parent = panel,
	})
	local errorLabel = Theme.label({
		Name = "Error",
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.new(0, 24, 1, -62),
		Size = UDim2.new(1, -48, 0, 20),
		TextSize = 14,
		TextColor3 = Theme.Colors.Accent,
		Text = "",
		Parent = panel,
	})
	local function setError(text: string?)
		errorLabel.Text = text or ""
	end

	local listView = view("List", panel)
	local createView = view("Create", panel)
	local passwordView = view("Password", panel)
	local roomView = view("Room", panel)

	local render: () -> ()

	-- Sends a request and shows its error, if any. One at a time.
	local function request(name: string, ...: any)
		if busy then
			return
		end
		busy = true
		setError(nil)
		local ok, message = Net.InvokeServer(name, ...)
		busy = false
		if not ok then
			setError("Something went wrong. Try again.")
		elseif type(message) == "string" then
			setError(message)
		end
		render()
	end

	-- List ------------------------------------------------------------------------------
	local scroll = Theme.create("ScrollingFrame", {
		Name = "Rooms",
		Size = UDim2.new(1, 0, 1, -8),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ScrollBarThickness = 4,
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		CanvasSize = UDim2.new(0, 0, 0, 0),
		Parent = listView,
	}, {
		Theme.create("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 6) }),
	}) :: ScrollingFrame
	local empty = Theme.label({
		Name = "Empty",
		Size = UDim2.new(1, 0, 0, 80),
		TextSize = 16,
		TextColor3 = Theme.Colors.TextDim,
		Text = "No rooms yet. Create one and invite your friends.",
		Parent = listView,
	})

	local function joinRoom(room: RoomInfo)
		if room.Private then
			pending = room
			render()
		else
			request("RoomJoin", room.Id, "")
		end
	end

	local function row(room: RoomInfo, order: number)
		local full = #room.Members >= GameConfig.RoomSize
		local line = Theme.create("Frame", {
			Name = "Room" .. room.Id,
			Size = UDim2.new(1, -8, 0, 52),
			BackgroundColor3 = Theme.Colors.Background,
			BackgroundTransparency = 0.3,
			BorderSizePixel = 0,
			LayoutOrder = order,
			Parent = scroll,
		}, { Theme.create("UICorner", { CornerRadius = UDim.new(0, 4) }) })
		Theme.label({
			Name = "RoomName",
			Position = UDim2.new(0, 14, 0, 4),
			Size = UDim2.new(1, -150, 0, 26),
			TextXAlignment = Enum.TextXAlignment.Left,
			TextTruncate = Enum.TextTruncate.AtEnd,
			TextWrapped = false,
			FontFace = Theme.Fonts.Title,
			TextSize = 18,
			Text = room.Name,
			Parent = line,
		})
		Theme.label({
			Name = "Info",
			Position = UDim2.new(0, 14, 0, 28),
			Size = UDim2.new(1, -150, 0, 18),
			TextXAlignment = Enum.TextXAlignment.Left,
			TextSize = 13,
			TextColor3 = if room.Private then Theme.Colors.Warning else Theme.Colors.Good,
			Text = string.format(
				"%s   %d/%d employees",
				if room.Private then "PRIVATE" else "PUBLIC",
				#room.Members,
				GameConfig.RoomSize
			),
			Parent = line,
		})
		button(if room.Starting then "STARTING" elseif full then "FULL" else "JOIN", {
			Name = "Join",
			AnchorPoint = Vector2.new(1, 0.5),
			Position = UDim2.new(1, -10, 0.5, 0),
			Size = UDim2.new(0, 110, 0, 34),
			AutoButtonColor = not (full or room.Starting),
			TextColor3 = if full or room.Starting then Theme.Colors.TextDim else Theme.Colors.Text,
			Parent = line,
		}, function()
			if not (full or room.Starting) then
				joinRoom(room)
			end
		end)
	end

	-- Create ----------------------------------------------------------------------------
	local private = false
	local nameBox = textBox("Room name", {
		Name = "RoomName",
		Size = UDim2.new(1, 0, 0, 42),
		Parent = createView,
	})
	local passwordBox = textBox("Password", {
		Name = "Password",
		Position = UDim2.new(0, 0, 0, 108),
		Size = UDim2.new(1, 0, 0, 42),
		Parent = createView,
	})
	local publicButton: TextButton
	local privateButton: TextButton
	local function drawPrivacy()
		for _, pair in { { publicButton, not private }, { privateButton, private } } do
			local target, on = pair[1] :: TextButton, pair[2] :: boolean
			target.BackgroundColor3 = if on then Theme.Colors.Text else Theme.Colors.Background
			target.TextColor3 = if on then Theme.Colors.Background else Theme.Colors.TextDim
		end
		passwordBox.Visible = private
	end
	publicButton = button("PUBLIC", {
		Name = "Public",
		Position = UDim2.new(0, 0, 0, 54),
		Size = UDim2.new(0.5, -5, 0, 40),
		Parent = createView,
	}, function()
		private = false
		drawPrivacy()
	end)
	privateButton = button("PRIVATE", {
		Name = "Private",
		Position = UDim2.new(0.5, 5, 0, 54),
		Size = UDim2.new(0.5, -5, 0, 40),
		Parent = createView,
	}, function()
		private = true
		drawPrivacy()
	end)
	Theme.label({
		Name = "Hint",
		Position = UDim2.new(0, 0, 0, 160),
		Size = UDim2.new(1, 0, 0, 40),
		TextXAlignment = Enum.TextXAlignment.Left,
		TextYAlignment = Enum.TextYAlignment.Top,
		TextSize = 13,
		TextColor3 = Theme.Colors.TextDim,
		Text = "Every room shows in the list. A private room asks for its password before anyone joins.",
		Parent = createView,
	})
	button("CREATE", {
		Name = "Confirm",
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.new(0, 0, 1, 0),
		Size = UDim2.new(0.5, -5, 0, 40),
		Parent = createView,
	}, function()
		request("RoomCreate", string.sub(nameBox.Text, 1, 40), private, string.sub(passwordBox.Text, 1, 32))
	end)
	button("CANCEL", {
		Name = "Cancel",
		AnchorPoint = Vector2.new(1, 1),
		Position = UDim2.new(1, 0, 1, 0),
		Size = UDim2.new(0.5, -5, 0, 40),
		Parent = createView,
	}, function()
		creating = false
		setError(nil)
		render()
	end)

	-- Password --------------------------------------------------------------------------
	local passwordTitle = Theme.label({
		Name = "Question",
		Size = UDim2.new(1, 0, 0, 30),
		TextXAlignment = Enum.TextXAlignment.Left,
		TextSize = 18,
		Parent = passwordView,
	})
	local joinBox = textBox("Password", {
		Name = "Password",
		Position = UDim2.new(0, 0, 0, 40),
		Size = UDim2.new(1, 0, 0, 42),
		Parent = passwordView,
	})
	button("JOIN", {
		Name = "Confirm",
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.new(0, 0, 1, 0),
		Size = UDim2.new(0.5, -5, 0, 40),
		Parent = passwordView,
	}, function()
		local room = pending
		if room then
			request("RoomJoin", room.Id, string.sub(joinBox.Text, 1, 32))
		end
	end)
	button("CANCEL", {
		Name = "Cancel",
		AnchorPoint = Vector2.new(1, 1),
		Position = UDim2.new(1, 0, 1, 0),
		Size = UDim2.new(0.5, -5, 0, 40),
		Parent = passwordView,
	}, function()
		pending = nil
		setError(nil)
		render()
	end)

	-- Room ------------------------------------------------------------------------------
	local slots: { TextLabel } = {}
	for index = 1, GameConfig.RoomSize do
		local slot = Theme.label({
			Name = "Slot" .. index,
			Position = UDim2.new(0, 0, 0, (index - 1) * 46),
			Size = UDim2.new(1, 0, 0, 40),
			BackgroundTransparency = 0.3,
			BackgroundColor3 = Theme.Colors.Background,
			TextXAlignment = Enum.TextXAlignment.Left,
			TextSize = 17,
			Parent = roomView,
		})
		Theme.create("UIPadding", { PaddingLeft = UDim.new(0, 14), Parent = slot })
		Theme.create("UICorner", { CornerRadius = UDim.new(0, 4), Parent = slot })
		slots[index] = slot
	end
	local waiting = Theme.label({
		Name = "Status",
		Position = UDim2.new(0, 0, 0, GameConfig.RoomSize * 46 + 4),
		Size = UDim2.new(1, 0, 0, 22),
		TextXAlignment = Enum.TextXAlignment.Left,
		TextSize = 14,
		TextColor3 = Theme.Colors.TextDim,
		Parent = roomView,
	})
	local startButton = button("START", {
		Name = "Start",
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.new(0, 0, 1, 0),
		Size = UDim2.new(0.5, -5, 0, 40),
		BackgroundColor3 = Theme.Colors.Accent,
		Parent = roomView,
	}, function()
		request("RoomStart")
	end)
	button("LEAVE", {
		Name = "Leave",
		AnchorPoint = Vector2.new(1, 1),
		Position = UDim2.new(1, 0, 1, 0),
		Size = UDim2.new(0.5, -5, 0, 40),
		Parent = roomView,
	}, function()
		setError(nil)
		Net.FireServer("RoomLeave")
	end)

	-- Bottom buttons (list view) --------------------------------------------------------
	local createButton = button("CREATE ROOM", {
		Name = "CreateRoom",
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.new(0, 24, 1, -16),
		Size = UDim2.new(0, 180, 0, 40),
		Parent = panel,
	}, function()
		creating = true
		setError(nil)
		nameBox.Text = me.DisplayName .. "'s store"
		passwordBox.Text = ""
		render()
	end)
	local backButton = button("BACK", {
		Name = "Back",
		AnchorPoint = Vector2.new(1, 1),
		Position = UDim2.new(1, -24, 1, -16),
		Size = UDim2.new(0, 140, 0, 40),
		Parent = panel,
	}, function()
		setError(nil)
		creating = false
		pending = nil
		Net.FireServer("RoomLeave")
		onBack()
	end)

	render = function()
		local mine: RoomInfo? = nil
		for _, room in rooms do
			for _, member in room.Members do
				if member.UserId == me.UserId then
					mine = room
				end
			end
		end
		if mine then
			creating = false
			pending = nil
		end
		if pending and not table.find(rooms, pending) then
			-- Refreshed: find the same room again by id, or drop it.
			local found = nil
			for _, room in rooms do
				if room.Id == (pending :: RoomInfo).Id then
					found = room
				end
			end
			pending = found
		end

		listView.Visible = not mine and not creating and not pending
		createView.Visible = not mine and creating
		passwordView.Visible = not mine and not creating and pending ~= nil
		roomView.Visible = mine ~= nil
		createButton.Visible = listView.Visible
		backButton.Visible = listView.Visible

		if mine then
			title.Text = mine.Name
			subtitle.Text = string.format(
				"%s room   %d/%d employees",
				if mine.Private then "Private" else "Public",
				#mine.Members,
				GameConfig.RoomSize
			)
			for index, slot in slots do
				local member = mine.Members[index]
				if member then
					slot.Text = member.Name .. (if member.UserId == mine.Host then "   (host)" else "")
					slot.TextColor3 = Theme.Colors.Text
				else
					slot.Text = "Empty chair"
					slot.TextColor3 = Theme.Colors.TextDim
				end
			end
			local host = mine.Host == me.UserId
			startButton.Visible = host
			waiting.Text = if mine.Starting
				then "Starting... going to your store."
				elseif host then "Start when everyone is here. You all wake up at the same table."
				else "Waiting for the host to start..."
		elseif creating then
			title.Text = "CREATE ROOM"
			subtitle.Text = "Name your store and choose who can join."
			drawPrivacy()
		elseif pending then
			title.Text = "PRIVATE ROOM"
			subtitle.Text = pending.Name
			passwordTitle.Text = "Enter the room's password:"
		else
			title.Text = "MULTIPLAYER"
			subtitle.Text =
				string.format("Rooms in this server   up to %d employees each", GameConfig.RoomSize)
			for _, child in scroll:GetChildren() do
				if child:IsA("Frame") then
					child:Destroy()
				end
			end
			for order, room in rooms do
				row(room, order)
			end
			empty.Visible = #rooms == 0
		end
	end

	Net.On("Rooms", function(list: { RoomInfo })
		rooms = list
		render()
	end)
	Net.On("RoomStarted", function()
		rooms = {}
		render()
		onPlay()
	end)

	render()
	return function()
		setError(nil)
		creating = false
		pending = nil
		-- Not in a room yet: this only asks for the current list.
		Net.FireServer("RoomLeave")
		render()
	end
end

return RoomsPage
