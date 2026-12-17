local AddOnName, AddOn, Util

describe("About", function()
	setup(function()
		AddOnName, AddOn = loadfile("Test/TestSetup.lua")(true, 'About')
		Util = LibStub:GetLibrary('LibUtil-1.2')
	end)
	teardown(function()
		After()
	end)

	describe("changelog", function()
		it("is parsed", function()
			local cl = AddOn.GetParsedChangeLog()
			assert(cl)
			print(Util.Objects.ToString(cl))
		end)

		it("stacks blocks below wrapped text and includes the full history in the scroll range", function()
			AddOnLoaded(AddOnName, true)
			AddOn:AddAbout()
			local scroll = AddOn.about.changeLog
			local createFontString = scroll.content.CreateFontString
			local blocks = {}
			local previous
			scroll.content.CreateFontString = function(self, ...)
				local fontString = createFontString(self, ...)
				local width, wrap, point, relativeTo, relativePoint
				fontString.SetWidth = function(_, value) width = value end
				fontString.SetWordWrap = function(_, value) wrap = value end
				fontString.SetPoint = function(_, ...) point, relativeTo, relativePoint = ... end
				fontString.GetStringHeight = function(self)
					assert.equal(scroll.content:GetWidth() - 6, width)
					assert.is_true(wrap)
					assert.equal("TOPLEFT", point)
					if previous then
						assert.equal(previous, relativeTo)
						assert.equal("BOTTOMLEFT", relativePoint)
					end
					local text = self:GetText()
					blocks[#blocks + 1] = text
					local _, lineBreaks = text:gsub("\n", "")
					-- The last entry in the first block wraps onto a second line.
					local extraLines = previous and 0 or 1
					previous = self
					return (lineBreaks + 1 + extraLines) * 12
				end
				return fontString
			end
			local limit
			scroll.GetHeight = function() return 326 end
			scroll.ScrollBar.slider.SetMinMaxValues = function(_, _, max) limit = max end
			scroll:GetScript("OnShow")(scroll)

			local lines = AddOn.GetParsedChangeLog()
			assert.is_true(#blocks > 1)
			assert.equal(table.concat(lines, "\n"), table.concat(blocks, "\n"))
			assert.equal((#lines + 1) * 12 + 6 - scroll:GetHeight(), limit)
		end)
	end)
end)
