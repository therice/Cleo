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

		it("lays out every entry and includes the last block in the scroll range", function()
			AddOnLoaded(AddOnName, true)
			AddOn:AddAbout()
			local scroll = AddOn.about.changeLog
			local createFontString = scroll.content.CreateFontString
			local blocks = {}
			scroll.content.CreateFontString = function(self, ...)
				local fontString = createFontString(self, ...)
				fontString.GetStringHeight = function(self)
					local text = self:GetText()
					blocks[#blocks + 1] = text
					local _, lineBreaks = text:gsub("\n", "")
					return (lineBreaks + 1) * 12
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
			assert.equal(#lines * 12 + 6 - scroll:GetHeight(), limit)
		end)
	end)
end)
