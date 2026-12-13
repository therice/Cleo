local _, AddOn = ...
local Util = AddOn:GetLibrary("Util")
--- @type LibClass
local Class = LibStub("LibClass-1.1")
--- @type Models.SemanticVersion
local SemanticVersion = AddOn.Package('Models').SemanticVersion
--- @type Models.Date
local Date = AddOn.Package('Models').Date
---- @type Models.SemanticVersion
local DefaultVersion = SemanticVersion(1, 0)

local Triggerable = {
	static = {
		triggers = {},
		AddTriggers = function(self, ...)
			local triggers = self.triggers
			for _, attr in Util.Objects.Each(...) do
				if not Util.Tables.ContainsValue(triggers, attr) then
					Util.Tables.Push(triggers, attr)
				end
			end
		end
	},
	included = function(_, clazz)
		clazz.isTriggerable = true
	end,
	TriggersNewRevision = function(self, attr)
		return Util.Tables.ContainsValue(self.clazz.static.triggers, attr)
	end
}
-- dumb, doing this for a workaround to get native LibClass toTable() functionality
local B = Class("B")
--- @class Models.Versioned
local Versioned = AddOn.Package('Models'):Class('Versioned', B):include(Triggerable)

function Versioned:initialize(version)
	B.initialize(self)
	--- @type Models.SemanticVersion
	self.version = version and SemanticVersion(version) or DefaultVersion
	--- @type number
	self.revision = GetServerTime()
end

-- version is for compatibility across definitions
-- revision says nothing about whether 'content' is the same, just tracks the iteration of the instance
function Versioned.ExcludeAttrsInHash(clazz)
	if clazz.static.isHashable then
		clazz.static:ExcludeAttrsInHash('version', 'revision')
	end
end

function Versioned.IncludeAttrsInRef(clazz)
	if clazz.static.isReferenceable then
		clazz.static:IncludeAttrsInRef('revision', 'version')
	end
end

function Versioned:toTable()
	local t = Versioned.super.toTable(self)
	-- Keep the entity payload and its hash compatible with older clients.
	t.modifiedAt = nil
	return t
end

function Versioned:afterReconstitute(instance)
	instance.version = SemanticVersion(instance.version)
	return instance
end

function Versioned:NewRevision(revision)
	revision = Util.Objects.Default(revision, GetServerTime())
	if not Util.Objects.IsNumber(revision) then error('revision must be a number') end
	self.modifiedAt = revision
	self.revision = math.max(revision, (self.revision or 0) + 1)
end

function Versioned:GetModifiedAt()
	return self.modifiedAt or self.revision
end

function Versioned:RevisionAsDate()
	return Date(self.revision, true)
end

function Versioned:__tostring()
	return format('%s (%d)', tostring(self.version), self.revision)
end