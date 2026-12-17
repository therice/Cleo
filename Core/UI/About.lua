--- @type AddOn
local _, AddOn = ...
local L, C = AddOn.Locale, AddOn.Constants
--- @type LibUtil
local Util = AddOn:GetLibrary("Util")
--- @type UI.Native
local UI = AddOn.Require('UI.Native')
---@type UI.Util
local UIUtil = AddOn.Require('UI.Util')
local Theme = AddOn.Require('UI.Theme')
--- @type UI.Native.Widget
local BaseWidget = AddOn.ImportPackage('UI.Native').Widget

local ParsedChangeLog = Util.Memoize.Memoize(
	function()
		--- @type Models.SemanticVersion
		local SemanticVersion= AddOn.Package('Models').SemanticVersion
		local VersionDecorator = UIUtil.ColoredDecorator(C.Colors.ItemHeirloom)
		local LineDecorator = UIUtil.ColoredDecorator(C.Colors.ItemArtifact)
		local ExtraDecorator = UIUtil.ColoredDecorator(C.Colors.Salmon)

		local latestVersion
		local parsed = Util.Tables.Map(
				Util.Strings.Split(AddOn.Changelog, "\n"),
				function(line, ...)
					local split = Util.Strings.Split(line, " ")

					if SemanticVersion.Is(split[1]) then
						local _, version = SemanticVersion.Create(split[1])
						if Util.Objects.IsNil(latestVersion) or version > latestVersion then
							latestVersion = version
						end

						local extra
						if #split > 1 then
							extra = Util.Tables.Concat(Util.Tables.Sub(split, 2), " ")
						end

						return VersionDecorator:decorate(tostring(version)) .. (extra and (' ' .. ExtraDecorator:decorate(extra)) or '')
					end

					return Util.Strings.IsEmpty(line) and " " or LineDecorator:decorate(line)
				end
		)

		return parsed, latestVersion
	end
)

function AddOn.GetParsedChangeLog()
	return ParsedChangeLog()
end

local function LayoutChangeLog(scroll)
	if scroll.hasEntries then return end

	local lines = ParsedChangeLog()
	local linesPerBlock, padding = 20, 3
	local width = scroll.content:GetWidth() - 2 * padding
	local height, previous = 2 * padding, nil
	-- Keep each font string short and measure it at its final wrapping width.
	for first = 1, #lines, linesPerBlock do
		local last = min(first + linesPerBlock - 1, #lines)
		local text = UI:New('Text', scroll.content, "", 12):Left():Top():Color(1, 1, 1)
		text:SetWidth(width)
		text:SetWordWrap(true)
		text:SetText(table.concat(lines, "\n", first, last))
		if previous then
			text:Point("TOPLEFT", previous, "BOTTOMLEFT")
		else
			text:Point("TOPLEFT", padding, -padding)
		end
		height = height + text:GetStringHeight()
		previous = text
	end

	scroll:Height(height)
	scroll.hasEntries = true
end

function AddOn:AddAbout()
	if not self.about then
		local lpad = self:Launchpad()
		local index, about = lpad:AddModule(AddOn.name, L["about"], true)
		about.image = UI:New('Texture', about, BaseWidget.ResolveTexture("cleopatra"))
			:Point("TOPRIGHT", -24, -30):Size(320, 200)
		about.authorLabel = UI:New('Text', about, L.author, 13):Point("TOPLEFT", 20, -46):Color(unpack(Theme.Muted))
		about.authorText = UI:New('Text', about, AddOn.author, 16)
			:Point("TOPLEFT", about.authorLabel, "BOTTOMLEFT", 0, -3):Color(unpack(Theme.Text))
		about.versionLabel = UI:New('Text', about, L.version, 13)
			:Point("TOPLEFT", about.authorText, "BOTTOMLEFT", 0, -14):Color(unpack(Theme.Muted))
		about.versionText = UI:New('Text', about, tostring(AddOn.version), 16)
			:Point("TOPLEFT", about.versionLabel, "BOTTOMLEFT", 0, -3):Color(unpack(Theme.Text))
		about.wowVersionLabel = UI:New('Text', about, format('WoW %s', L.version), 13)
			:Point("TOPLEFT", about.versionText, "BOTTOMLEFT", 0, -14):Color(unpack(Theme.Muted))
		about.wowVersionText = UI:New('Text', about, tostring(AddOn.BuildInfo.version), 16)
			:Point("TOPLEFT", about.wowVersionLabel, "BOTTOMLEFT", 0, -3):Color(unpack(Theme.Text))
		about.changeLog = UI:New('ScrollFrame', about):Size(660, 326):Point("TOP", 0, -274)
			:OnShow(LayoutChangeLog, true)
		about.changeLog:LayerBorder(1, unpack(Theme.Border))
		about.changeLog.header = UI:New('Text', about.changeLog, L['change_log'], 14)
			:Point("BOTTOMLEFT", about.changeLog, "TOPLEFT", 0, 10):Left():Color(unpack(Theme.Text))
		lpad:SetModuleIndex(index)

		self.about = about
	end
end
