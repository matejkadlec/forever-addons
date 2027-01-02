-- A stub frame as Blizzard's WowStyle1DropdownTemplate writes its button's text (Blizzard_Menu, FRV-1351): GenerateMenu makes
-- the menu from the function of SetupMenu and writes the text, that of SetSelectionText's function, else the selected
-- entries'. Shown() is the template's own OnShow, which does the same without the AddOn. made counts the menus.
local Dropdown = {}

function Dropdown.Client(frame)
    frame.made, frame.says = 0, nil
    function frame:SetupMenu(generator) self.menuGenerator = generator end
    function frame:SetSelectionText(fn) self.selectionFunc = fn end
    function frame:GetText() return self.says end
    function frame:GenerateMenu()
        local selected = {}
        self.made = self.made + 1
        local function Entry(_, text, isSelected, _, data)
            if isSelected(data) then selected[#selected + 1] = text end
        end
        self.menuGenerator(self, { CreateRadio = Entry, CreateCheckbox = Entry })
        self.says = self.selectionFunc and self.selectionFunc() or table.concat(selected, ", ")
    end
    function frame:Shown() self:GenerateMenu() end
    return frame
end

return Dropdown
