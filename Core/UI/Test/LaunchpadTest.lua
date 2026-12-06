local AddOnName, AddOn

describe("Launchpad", function()
	setup(function()
		AddOnName, AddOn = loadfile("Test/TestSetup.lua")(true)
		AddOnLoaded(AddOnName, true)
	end)
	teardown(function()
		After()
	end)

	describe("is", function()
		it("created", function()
			AddOn:ToggleLaunchpad()
		end)

		it("refreshes the metrics shown on each tab", function()
			AddOn:PrepareForLaunch()
			local metrics = AddOn:GetModule("Metrics")
			local tabs = metrics.interfaceFrame.tabs
			local rebuild = metrics.BuildScrollingTable
			local requested
			metrics.BuildScrollingTable = function(_, tab) requested = tab end
			finally(function() metrics.BuildScrollingTable = rebuild end)

			for index = 1, tabs.tabCount do
				tabs:SetTo(index)
				local tab = tabs:Get(index)
				assert.equals(AddOn.Locale["refresh"], tab.refresh.Text:GetText())
				requested = nil
				tab.refresh:GetScript("OnClick")()
				assert.is_true(rawequal(tab, requested))
			end
		end)
	end)
end)