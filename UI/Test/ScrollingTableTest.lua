local AddOn, ST, STColumnBuilder, STCellBuilder, Util

describe("Scrolling Table", function()
    setup(function()
        _, AddOn = loadfile("Test/TestSetup.lua")(true, 'UI_ST')
        ST = AddOn.Require('UI.ScrollingTable')
        STColumnBuilder, STCellBuilder =
            AddOn.Package('UI.ScrollingTable').ColumnBuilder,
            AddOn.Package('UI.ScrollingTable').CellBuilder
        Util = AddOn:GetLibrary('Util')
    end)

    teardown(function()
        After()
    end)

    describe("is", function()
        it("loaded and initialized", function()
            assert(ST)
            assert(STColumnBuilder)
            assert(STCellBuilder)
        end)
    end)

    it("preserves the scrollbar offset when the filter range changes", function()
        local st = ST.New(STColumnBuilder():column("value"):width(100):build(), 2, 20)
        local bar = st.scrollframe.ScrollBar
        local slider = bar.slider
        local lower, upper, offset = 0, 0, 0
        slider.GetMinMaxValues = function() return lower, upper end
        slider.GetValue = function() return offset end
        slider.SetMinMaxValues = function(_, first, last) lower, upper = first, last end
        slider.SetValue = function(_, value) offset = math.max(lower, math.min(upper, value)) end

        local rows = {}
        for i = 1, 6 do rows[i] = {cols = {{value = i}}} end
        st:SetData(rows)
        bar:SetValue(40)

        local shown = 5
        st:SetFilter(function(_, row) return row.cols[1].value <= shown end)
        assert.equals(60, upper)
        assert.equals(40, bar:GetValue())

        shown = 3
        st:DoFilter()
        assert.equals(20, upper)
        assert.equals(20, bar:GetValue())
        assert.same({1, 2, 3}, st.filtered)
    end)

    describe("column builder", function()
        it("builds", function()
            local cols =
                STColumnBuilder()
                    :column(""):width(20)
                    :column("name"):width(120):defaultsort(STColumnBuilder.Ascending)
                    :column("rank"):width(120):defaultsort(STColumnBuilder.Ascending):sortnext(6)
                    :column("ep"):width(60):defaultsort(STColumnBuilder.Descending):sortnext(5)
                    :column("gp"):width(60):defaultsort(STColumnBuilder.Descending):sortnext(2)
                    :column("pr"):width(60):sort(STColumnBuilder.Descending):sortnext(4)
                    :build()
            assert.is.same(
                    cols,
                    {
                        {name = '', width = 20},
                        {defaultsort = 1, name = 'name', width = 120},
                        {name = 'rank', sortnext = 6, defaultsort = 1, width = 120},
                        {sortnext = 5, defaultsort = 2, name = 'ep', width = 60},
                        {sortnext = 2, defaultsort = 2, name = 'gp', width = 60},
                        {sortnext = 4, sort = 2, name = 'pr', width = 60}
                    }
            )
        end)
    end)
    describe("cell builder", function()
        it("builds", function()
            local cells =
                STCellBuilder()
                    :cell(1)
                    :classColoredCell('value', 'rogue')
                    :build()

            assert.is.same(
                    cells,
                    {
                        {value = 1},
                        {value = 'value', color = {a = 1, b = 1, g = 1, r = 1}}
                    }
            )

            local f = CreateFrame('frame')
            cells = STCellBuilder():classIconCell('warlock'):build()
            -- CLASS_ICON_TCOORDS is empty in our test framework
            cells[1].DoCellUpdate(_, f)
            assert.equal(f:GetNormalTexture().texture, 'Interface/ICONS/INV_Misc_QuestionMark')
        end)

        it("requires two clicks on the same record when a remove cell is reused", function()
            local removed = {}
            local records = {{id = 1}, {id = 2}}
            local cell = CreateFrame("Button")
            local delete = STCellBuilder():deleteCell(function(_, data, row)
                removed[#removed + 1] = data[row].id
            end):build()[1]

            delete.DoCellUpdate(nil, cell, records, nil, nil, 1)
            local button = cell.deleteButton
            button:GetScript("OnClick")(button)
            delete.DoCellUpdate(nil, cell, records, nil, nil, 2)
            assert.is_true(button == cell.deleteButton)
            button:GetScript("OnClick")(button)
            assert.same({}, removed)
            button:GetScript("OnClick")(button)
            assert.same({2}, removed)
        end)
    end)
end)
