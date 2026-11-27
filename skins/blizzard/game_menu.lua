pfUI:RegisterSkin("Game Menu", "vanilla:tbc", function ()
  StripTextures(GameMenuFrame)
  CreateBackdrop(GameMenuFrame, nil, true, .75)
  CreateBackdropShadow(GameMenuFrame)

  GameMenuFrame:SetWidth(GameMenuFrame:GetWidth() - 30)
  if pfUI.expansion == 'tbc' then
    GameMenuFrame:SetHeight(GameMenuFrame:GetHeight() + 10)
  elseif pfUI.expansion == 'vanilla' then
    GameMenuFrame:SetHeight(GameMenuFrame:GetHeight() + 6)
  end

  local title = GetNoNameObject(GameMenuFrame, "FontString", "ARTWORK", MAIN_MENU)
  title:SetTextColor(1,1,1,1)
  title:ClearAllPoints()
  title:SetPoint("TOP", GameMenuFrame, "TOP", 0, 16)
  title:SetFont(pfUI.font_default, C.global.font_size + 2, "OUTLINE")

  local pfUIButton = CreateFrame("Button", "GameMenuButtonPFUI", GameMenuFrame, "GameMenuButtonTemplate")
  pfUIButton:SetPoint("TOP", 0, -10)
  pfUIButton:SetText(T["|cff33ffccpf|cffffffffUI|cffcccccc Config"])
  pfUIButton:SetScript("OnClick", function()
    if pfUI.ShowGUI then pfUI:ShowGUI() end
    HideUIPanel(GameMenuFrame)
  end)
  SkinButton(pfUIButton)

  local point, relativeTo, relativePoint, xOffset, yOffset = GameMenuButtonOptions:GetPoint()
  GameMenuButtonOptions:SetPoint(point, relativeTo, relativePoint, xOffset, yOffset - 22)

  local buttons = {
    GameMenuButtonOptions,
    GameMenuButtonSoundOptions,
    GameMenuButtonUIOptions,
    GameMenuButtonKeybindings,
    GameMenuButtonMacros,
    GameMenuButtonRatings,
    GameMenuButtonLogout,
    GameMenuButtonQuit,
    GameMenuButtonContinue,
  }

  for _, button in pairs(buttons) do
    if button then SkinButton(button) end
  end

  -- 兜底：皮肤化 GameMenuFrame 里所有「可见、有文字」的按钮子级，
  -- 覆盖 Turtle 客户端 / 第三方插件动态插入主菜单的按钮（如「插件设置」），
  -- 这些按钮不在上面的硬编码列表里，不兜底就会残留原生金色 hover。
  -- 只收 Button + IsShown + 有非空 GetText 的子级，跳过关闭类纯图形按钮。
  local function SkinGameMenuButtons(parent)
    if not parent then return end
    local children = { parent:GetChildren() }
    for _, child in ipairs(children) do
      if child and child.GetObjectType and child:GetObjectType() == "Button" then
        if child:IsShown() and child.GetText and child:GetText() ~= "" then
          SkinButton(child)
        end
      end
    end
  end
  SkinGameMenuButtons(GameMenuFrame)
end)
