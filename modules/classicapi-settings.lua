-- ClassicAPI 设置面板皮肤
-- ========================
-- ClassicAPI（客户端 DLL）内嵌的 !!!ClassicAPI addon 复刻了现代客户端的
-- 「设置」(Settings) 系统：ESC → 插件设置（或 ESC → 选项里的 ClassicAPI/插件标签页）
-- 打开的是一个叫 SettingsPanel 的窗口，左侧分类列表 + 右侧设置项（交互按键、
-- 软目标图标、战斗、界面等）。它用的是现代暴雪模板体系，控件是动态实例化的，
-- 视觉是「1.12 原生贴图 + 现代布局」，和 pfUI 的极简暗色风格不搭。
--
-- 本模块在 SettingsPanel 出现后，把它统一换成 pfUI 皮肤：
--   1. 主窗口：清掉原生 Bg/NineSlice 标题栏纹理，套 pfUI 面板（legacy 模式）。
--   2. 顶部 ClassicAPI / 插件 两个标签页、关闭/应用/默认设置按钮、标题栏 ×、搜索框。
--   3. 左侧分类项按钮的选中高亮纹理（原生白色渐变 → 清掉）。
--   4. ⛔ 关键：设置项控件（复选框/滑块/下拉/颜色选择器）不是 SettingsPanel 的
--      静态子级，而是 SettingsList 的 ScrollBox（WowScrollBoxList）数据驱动 +
--      factory 池化创建的 element frame。GetChildren/EnumerateFrames 都枚举不到，
--      只能用 ScrollBox 官方接口 EnumerateFrames()/ForEachFrame() 遍历。
--      ⇒ 皮肤靠 ScrollUtil.AddAcquiredFrameCallback 在 element 每次 acquire 时套，
--         iterateExisting=true 立即对已渲染的 element 套一遍。
--
-- 全部可选：ClassicAPI 未加载时本模块静默返回，绝不影响无 DLL 环境。

pfUI:RegisterModule("classicapi-settings", "vanilla", function ()
  -- 只在 ClassicAPI 存在时才做皮肤；缺失则静默返回。
  if not pfUI.api.HasClassicAPI() then return end

  local function say(str)
    DEFAULT_CHAT_FRAME:AddMessage("|cff33ffccpfUI|r: " .. tostring(str))
  end

  -- 统一给控件套 pfUI 标准底板（与游戏「选项」面板同一套配色）：
  -- ⛔ 之前手动硬编码 SetBackdropColor(0,0,0) + SetBackdropBorderColor(0.5) 导致
  --    滑块轨道变纯黑无框、下拉框变突兀黑块、复选框沉底 —— 越改越差。
  --    正确做法 = 照搬游戏选项皮肤的 CreateBackdrop(f, nil, true)，让 pfUI 的
  --    appearance.border.background/color 统一配色生效，与选项面板完全一致。
  local function SkinBox(f)
    if not f then return end
    pcall(pfUI.api.CreateBackdrop, f, nil, true)
  end

  -- 非 legacy 版：建 f.backdrop 子帧（pfUI SkinCheckbox/SkinDropDown 的标准做法）。
  -- 对某些复刻 Frame（下拉框/EditBox）legacy SetBackdrop 不生效，用子帧更可靠。
  local function SkinBoxFrame(f)
    if not f then return end
    pcall(pfUI.api.CreateBackdrop, f, nil, nil)
  end

  -- 把 UIPanelButtonTemplate 风格的按钮（关闭/应用/默认设置）皮肤化。
  local function SkinPanelButton(b)
    if not b or b.pfCapiBtn then return end
    b.pfCapiBtn = true
    pcall(pfUI.api.SkinButton, b)
    -- SkinButton 只改字体不改颜色，原生按钮文字是金色，这里统一压成白色。
    if b.SetTextColor then
      pcall(b.SetTextColor, b, 1, 1, 1, 1)
    end
  end

  -- 左侧分类项按钮：清掉原生选中高亮纹理（BACKGROUND 层的白色渐变 Texture），
  -- 套可见边框底板 + 统一字体。
  local function SkinCategoryButton(b)
    if not b or b.pfCapiCat then return end
    b.pfCapiCat = true
    pcall(pfUI.api.StripTextures, b)
    SkinBox(b)
    if b.Label then
      pcall(b.Label.SetFont, b.Label, pfUI.font_default, pfUI_config.global.font_size, "OUTLINE")
    end
  end

  -- 清除一个 frame 下所有 atlas 纹理：遍历 GetRegions，对每个 Texture 同时
  -- SetTexture(nil) + SetAtlas(nil)（ClassicAPI 的 atlas 需要 SetAtlas 才能清）。
  -- 只清纹理、不 Hide。
  local function ClearAtlas(frame)
    if not frame or not frame.GetRegions then return end
    local regions = { frame:GetRegions() }
    for _, r in ipairs(regions) do
      if r and r.SetTexture then
        pcall(r.SetTexture, r, nil)
      end
      if r and r.SetAtlas then
        pcall(r.SetAtlas, r, nil)
      end
    end
  end

  -- ⛔ 关键：按钮的 atlas 外框（checkbox-minimal）通过 NormalTexture 的 atlas 机制渲染，
  --   GetRegions() 拿不到。SetAtlas(nil) 清了内容但纹理对象仍 shown（残留）。
  --   最彻底可靠 = 直接 Hide 纹理对象（1.12 原生 API，100% 生效）。
  --   keepChecked=true 时保留 Checked/DisabledChecked（勾选标记），只 Hide 外框。
  local function HideButtonTextures(b, keepChecked)
    if not b then return end
    -- ⛔ 必须包含 "Disabled"：步进按钮在「值为第一项」时减按钮(◀)是 Disabled 状态，
    --    原生箭头走 GetDisabledTexture()（灰暗箭头/暗块），之前没 Hide ⇒ 初始左箭头是黑框。
    --    点右侧 ▶ 把值改到第二项 ⇒ 减按钮变 Normal（已 Hide）⇒ 左箭头才恢复正常。
    local list = { "Normal", "Pushed", "Highlight", "Disabled" }
    if not keepChecked then
      list = { "Normal", "Pushed", "Highlight", "Disabled", "Checked", "DisabledChecked" }
    end
    for _, m in ipairs(list) do
      local getter = b["Get" .. m .. "Texture"]
      if getter then
        local ok, t = pcall(getter, b)
        if ok and t then
          if t.Hide then pcall(t.Hide, t) end
          -- ⛔ atlas 双重保险：Hide 后按钮状态切换可能重新 Show，同时 SetAtlas(nil)
          --    清掉 atlas 内容，即使重新 shown 也是空白。
          if t.SetAtlas then pcall(t.SetAtlas, t, nil) end
        end
      end
    end
    -- 兜底：SetXxxTexture("") 清 1.12 普通贴图
    pcall(b.SetNormalTexture, b, "")
    pcall(b.SetPushedTexture, b, "")
    pcall(b.SetHighlightTexture, b, "")
    pcall(b.SetDisabledTexture, b, "")
    if not keepChecked then
      if b.SetCheckedTexture then pcall(b.SetCheckedTexture, b, "") end
      if b.SetDisabledCheckedTexture then pcall(b.SetDisabledCheckedTexture, b, "") end
    end
  end

  -- 灰白化一个 frame 的所有 Texture region（含 atlas 箭头/勾选标记），贴近暗色风格。
  local function GrayTextures(frame, gray)
    if not frame then return end
    -- 先灰白化 NormalTexture / PushedTexture / HighlightTexture（atlas 走这些，不在 GetRegions）
    for _, m in ipairs({ "Normal", "Pushed", "Highlight", "Checked", "DisabledChecked" }) do
      local getter = frame["Get" .. m .. "Texture"]
      if getter then
        local ok, t = pcall(getter, frame)
        if ok and t and t.SetVertexColor then
          pcall(t.SetVertexColor, t, gray, gray, gray, 1)
        end
      end
    end
    -- 再灰白化 GetRegions 里的残留 Texture
    if frame.GetRegions then
      for _, r in ipairs({ frame:GetRegions() }) do
        if r and r.SetVertexColor then
          pcall(r.SetVertexColor, r, gray, gray, gray, 1)
        end
      end
    end
  end

  -- 复选框：CheckButton（atlas checkbox-minimal 外框 / checkmark-minimal 勾选）。
  -- Hide 掉外框（Normal/Pushed/Highlight），保留勾选标记，套可见边框的 pfUI 方框。
  -- ⛔ 不能设一次性守卫：element 池化复用后 ClassicAPI 会把 Normal atlas 重新 shown，
  --    必须每次 acquire 都重新 Hide。SkinBox（CreateBackdrop）用独立守卫只做一次。
  local function SkinCapiCheckbox(cb)
    if not cb then return end
    HideButtonTextures(cb, true)
    if not cb.pfCapiBox then
      cb.pfCapiBox = true
      SkinBox(cb)
    end
  end

  -- 滑块：对齐 pfUI SkinSlider 的标准做法（CreateBackdrop + 橙色 thumb + 固定细尺寸）。
  -- ⛔ 之前 ClearAtlas 清轨道后 thumb 尺寸失控（变黄色大色块），且 SkinBox 硬编码纯黑
  --    让轨道变无框黑条。这里照搬 pfUI SkinSlider 的尺寸逻辑（横向：frame 高 10、
  --    thumb 高=frame 高、thumb 宽 17）。
  local function SkinCapiSlider(sl)
    if not sl or sl.pfCapiSkin then return end
    sl.pfCapiSkin = true
    -- 清掉轨道 atlas（原生 Minimal_SliderBar_Left/Right/Middle），露出 pfUI backdrop 轨道
    ClearAtlas(sl)
    local thumb = sl.GetThumbTexture and sl:GetThumbTexture()
    if thumb then
      pcall(thumb.SetTexture, thumb, 1, 0.82, 0)
      -- 对齐 pfUI SkinSlider：横向 frame 高 10，thumb 高=frame 高、宽 17
      local orient = nil
      if sl.GetOrientation then
        local okO, o = pcall(sl.GetOrientation, sl)
        if okO then orient = o end
      end
      if orient == "VERTICAL" then
        pcall(sl.SetWidth, sl, 10)
        pcall(thumb.SetHeight, thumb, 22)
        pcall(thumb.SetWidth, thumb, sl.GetWidth and sl:GetWidth() or 10)
      else
        pcall(sl.SetHeight, sl, 10)
        pcall(thumb.SetHeight, thumb, 10)
        pcall(thumb.SetWidth, thumb, 17)
      end
    end
    -- ⛔ 不再套 SkinBox：横向滑块的黑底细边框底板是多余装饰（用户确认可去掉），
    --    只保留黄色 thumb + 原生轨道，界面更简洁。
  end

  -- 步进按钮（◀ ▶）：去掉黑框，只保留灰白箭头。
  -- ⛔ 箭头是 NormalTexture 的 atlas，SetVertexColor 无效 ⇒ Hide 原生 atlas + 自建灰白箭头
  --   （复用 pfUI img:left/img:right）。不套 SkinBox（用户确认步进按钮不要黑框）。
  -- dir: "left" = 减按钮，否则 = 加按钮。每次重做 Hide（应对 element 复用）。
  local function SkinCapiStepper(b, dir)
    if not b then return end
    b.pfCapiStepper = true
    -- Hide 原生 atlas 箭头（Normal/Pushed/Highlight）
    HideButtonTextures(b, false)
    -- ⛔ 清除残留黑框：早期版本 SkinCapiStepper 套过 SkinBox(b)（legacy CreateBackdrop），
    --    去掉 SkinBox 后旧 backdrop 仍残留（黑框）。SetBackdrop(nil) 清掉。
    pcall(b.SetBackdrop, b, nil)
    if b.backdrop then pcall(b.backdrop.Hide, b.backdrop) end
    -- 自建灰白箭头
    if not b.pfArrow and b.CreateTexture and dir and pfUI.media and pfUI.media["img:" .. dir] then
      b.pfArrow = b:CreateTexture(nil, "ARTWORK")
      if b.pfArrow then
        pcall(b.pfArrow.SetPoint, b.pfArrow, "CENTER", b, "CENTER", 0, 0)
        pcall(b.pfArrow.SetTexture, b.pfArrow, pfUI.media["img:" .. dir])
        pcall(b.pfArrow.SetVertexColor, b.pfArrow, 0.8, 0.8, 0.8, 1)
        pcall(b.pfArrow.SetWidth, b.pfArrow, 10)
        pcall(b.pfArrow.SetHeight, b.pfArrow, 10)
      end
    end
  end

  -- 下拉框（含内部 EditBox 显示"正前方"/数字）：
  -- Hide 原生 atlas 背景/箭头 + 自建灰白箭头 + 清 EditBox 白底套暗色底板。
  -- ⛔ 不能设一次性守卫：element 复用后 Native atlas 会被重新 shown，必须每次重 Hide。
  local function SkinCapiDropdown(control)
    if not control then return end
    SkinCapiStepper(control.DecrementButton, "left")
    SkinCapiStepper(control.IncrementButton, "right")
    -- ⛔ 兜底：步进按钮字段名可能不是 DecrementButton/IncrementButton（截图里「交互方向」
    --   左箭头带黑框 = 它没被上面的显式调用命中）。遍历 control 所有 Button 字段，
    --   按字段名猜方向（decrement/left/prev→左，increment/right/next→右），统一去黑框。
    pcall(function()
      for k, v in pairs(control) do
        if type(v) == "table" and type(k) == "string" and v.GetObjectType
          and v ~= control.Dropdown and v ~= control.DecrementButton and v ~= control.IncrementButton then
          local oko, ot = pcall(v.GetObjectType, v)
          if oko and ot == "Button" then
            local lk = string.lower(k)
            local dir = nil
            if string.find(lk, "decrement") or string.find(lk, "left") or string.find(lk, "prev") or string.find(lk, "decrease") then
              dir = "left"
            elseif string.find(lk, "increment") or string.find(lk, "right") or string.find(lk, "next") or string.find(lk, "increase") then
              dir = "right"
            end
            SkinCapiStepper(v, dir)
          end
        end
      end
    end)
    local dd = control.Dropdown
    if dd then
      -- ⛔ Normal/Highlight 是 atlas（WowStyle2Dropdown 原生背景 + hover 高亮 + 下拉箭头），
      --   SetVertexColor 对 atlas 无效 ⇒ 必须 Hide 纹理对象。
      HideButtonTextures(dd, false)
      -- Hide GetRegions 里的原生 atlas 背景（SetTexture(nil) 清不掉 atlas，必须 Hide）。
      --   跳过自建 pfArrow；用 SetTexture 判断排除 FontString，避免误 Hide 下拉框文字。
      if dd.GetRegions then
        for _, r in ipairs({ dd:GetRegions() }) do
          if r and r.Hide and r.SetTexture and r ~= dd.pfArrow then
            pcall(r.Hide, r)
          end
        end
      end
      -- 自建灰白下拉箭头（复用 pfUI img:down，靠右）。每次重建贴图，防复用/清理把箭头清掉。
      if dd.CreateTexture and pfUI.media and pfUI.media["img:down"] then
        if not dd.pfArrow then
          dd.pfArrow = dd:CreateTexture(nil, "OVERLAY")
        end
        local ar = dd.pfArrow
        if ar then
          pcall(ar.ClearAllPoints, ar)
          pcall(ar.SetPoint, ar, "RIGHT", dd, "RIGHT", -8, 0)
          pcall(ar.SetTexture, ar, pfUI.media["img:down"])
          pcall(ar.SetVertexColor, ar, 0.8, 0.8, 0.8, 1)
          pcall(ar.SetWidth, ar, 12)
          pcall(ar.SetHeight, ar, 12)
        end
      end
      -- ⛔ 下拉框黑框：用非 legacy（建 dd.backdrop 子帧），legacy SetBackdrop 对复刻 Frame 不生效。
      --    每次重套（CreateBackdrop 幂等），防 element 复用后 backdrop 丢失。
      SkinBoxFrame(dd)
      -- 内部 EditBox：WowStyle2DropdownTemplate 的 EditBox 用 parentKey 挂载，
      -- 按常见字段名探测 + GetChildren 递归兜底。
      local function skinEditbox(f, depth)
        if not f or depth > 3 then return end
        local isEdit = false
        if f.GetObjectType then
          local okE, t = pcall(f.GetObjectType, f)
          if okE and t == "EditBox" then isEdit = true end
        end
        if isEdit then
          ClearAtlas(f)
          pcall(f.DisableDrawLayer, f, "BACKGROUND")
          pcall(pfUI.api.StripTextures, f, true, "BACKGROUND")
          -- ⛔ EditBox 走 legacy（f:SetBackdrop），非 legacy 子帧对 EditBox 不生效。
          SkinBox(f)
          return
        end
        if f.GetChildren then
          for _, c in ipairs({ f:GetChildren() }) do skinEditbox(c, depth + 1) end
        end
      end
      skinEditbox(dd, 0)
      for _, key in ipairs({ "Text", "EditBox", "text", "Edit", "ValueText", "DisplayText" }) do
        local e = dd[key]
        if e then
          local isEdit2 = false
          if e.GetObjectType then
            local okE2, t2 = pcall(e.GetObjectType, e)
            if okE2 and t2 == "EditBox" then isEdit2 = true end
          end
          if isEdit2 then skinEditbox(e, 0) end
        end
      end
    end
  end

  -- 颜色选择器：Button（有色块）。保留色块，只套可见边框底板。
  local function SkinCapiColorSwatch(sw)
    if not sw or sw.pfCapiSkin then return end
    sw.pfCapiSkin = true
    SkinBox(sw)
  end

  -- 数字输入框（"交互范围"=10、"图标大小"=19 这类）：数值 EditBox 是 element.EditBox
  -- 字段（parentKey 挂载，GetChildren 枚举不到）。清原生纹理 + 套 pfUI 暗底细边框。
  -- ⛔ EditBox 必须用 legacy CreateBackdrop（f:SetBackdrop 直接作用在 EditBox 上），
  --    非 legacy（建 f.backdrop 子帧）对 EditBox 不生效（pfUI 官方 skins/blizzard 里
  --    所有 EditBox 一律 `CreateBackdrop(eb, nil, true)` 走 legacy）。
  local function SkinNumericEdit(e)
    if not e then return end
    ClearAtlas(e)
    pcall(e.DisableDrawLayer, e, "BACKGROUND")
    pcall(pfUI.api.StripTextures, e, true, "BACKGROUND")
    SkinBox(e)
    -- ⛔ 数值框默认 ~90px 宽（ClassicAPI 布局），数字"10"/"19"只占左边 1/6，右侧一大片
    --    空白，看起来没跟上方复选框对齐。缩到紧凑宽度（对齐复选框列 ~28px），
    --    收紧文字内边距让数字不顶边。SetWidth 幂等，element 复用后每次重设即可。
    pcall(e.SetWidth, e, 50)
    pcall(e.SetTextInsets, e, 4, 4, 0, 0)
    -- 整体左移一点：读原始锚点，x 偏移固定减 SHIFT（只记一次，每次重跑都重设，幂等，
    --   防 element 复用后 ClassicAPI 重新 SetPoint 顶回位置）。
    local SHIFT = 6
    if e.GetPoint then
      if e.pfCapiOrigPts == nil then
        e.pfCapiOrigPts = {}
        local n = 1
        if e.GetNumPoints then
          local okn, nn = pcall(e.GetNumPoints, e)
          if okn and nn and nn > 0 then n = nn end
        end
        for i = 1, n do
          local okg, pt, relTo, relPt, xOfs, yOfs = pcall(e.GetPoint, e, i)
          if okg and pt then
            table.insert(e.pfCapiOrigPts, { pt, relTo, relPt, xOfs or 0, yOfs or 0 })
          end
        end
      end
      if table.getn(e.pfCapiOrigPts) > 0 then
        pcall(e.ClearAllPoints, e)
        for _, p in ipairs(e.pfCapiOrigPts) do
          pcall(e.SetPoint, e, p[1], p[2], p[3], p[4] - SHIFT, p[5])
        end
      end
    end
  end

  -- ⛔ 核心：皮肤化一个设置项 element frame。element 是 SettingsList 的 ScrollBox
  --   数据驱动创建的，子控件都通过 parentKey 挂在 element 上（普通字段）：
  --     element.Checkbox            → CheckButton
  --     element.SliderWithSteppers.Slider → Slider（+ 步进按钮）
  --     element.Control              → Dropdown（+ Decrement/Increment）
  --     element.ColorSwatch          → Button
  --   用 GetObjectType 判断控件类型，比猜 Mixin 名可靠得多。
  local function SkinElement(element)
    if not element then return end
    -- ⛔ 不能设 element.pfCapiElem 一次性守卫：element 池化复用后 ClassicAPI 会把
    --    子控件（复选框 Normal atlas、下拉框 atlas）重新 shown，必须每次 acquire 重跑。
    --    各子皮肤函数内部用独立守卫区分「每次重做」（Hide 纹理）与「只做一次」（CreateBackdrop）。

    -- 直接按字段拿已知子控件（dump 已验证：Checkbox=CheckButton、Control=Frame、
    --   ColorSwatch=Button，字段存在即类型已知，无需再 GetObjectType 判断）。
    if element.Checkbox then
      SkinCapiCheckbox(element.Checkbox)
    end
    if element.SliderWithSteppers then
      local sws = element.SliderWithSteppers
      if sws.Slider then SkinCapiSlider(sws.Slider) end
      SkinCapiStepper(sws.DecrementButton, "left")
      SkinCapiStepper(sws.IncrementButton, "right")
      if sws.EditBox then SkinNumericEdit(sws.EditBox) end
    end
    if element.Control then
      SkinCapiDropdown(element.Control)
    end
    if element.ColorSwatch then
      SkinCapiColorSwatch(element.ColorSwatch)
    end
    if element.Button then
      SkinPanelButton(element.Button)
    end
    -- ⛔ 数字输入框：字段名是 element.EditBox（dump 已确认「交互范围」「图标大小」都是
    --   EditBox=[EditBox]），直接按字段套框，不做递归遍历（递归 pairs 会踩坏整个 element
    --   皮肤循环）。
    if element.EditBox then
      SkinNumericEdit(element.EditBox)
    end

    -- 兜底：递归遍历 element 的 GetChildren 子链，按 object type 套皮肤。
    -- （element 内部是标准 parent 链，GetChildren 一定能拿到。）
    local function walk(f, depth)
      if not f or depth > 4 then return end
      local ot = nil
      if f.GetObjectType then
        local ok, t = pcall(f.GetObjectType, f)
        if ok then ot = t end
      end
      if ot == "CheckButton" then
        SkinCapiCheckbox(f)
      elseif ot == "Slider" then
        SkinCapiSlider(f)
      elseif ot == "EditBox" then
        ClearAtlas(f)
        pcall(f.DisableDrawLayer, f, "BACKGROUND")
        pcall(pfUI.api.StripTextures, f, true, "BACKGROUND")
        -- ⛔ EditBox 走 legacy（f:SetBackdrop），非 legacy 子帧对 EditBox 不生效。
        SkinBox(f)
      elseif ot == "Button" then
        -- 步进按钮已通过显式字段（DecrementButton/IncrementButton）处理过，跳过。
        if not f.pfCapiStepper then
          -- 普通按钮：清原生贴图 + 套 pfUI 按钮皮肤
          SkinPanelButton(f)
        end
      elseif ot == "Frame" then
        -- 普通 Frame（容器）：只清原生灰底纹理，不套 SkinBox。
        -- ⛔ 容器 Frame 套黑底会造成整行黑条/文字黑块（滑块行标签、滑块容器都是
        --    用户确认不需要的背景）。真正的控件（复选框/下拉框/滑块/步进/按钮）
        --    都有专门皮肤函数，容器 Frame 不该有黑底。
        if depth > 0 then
          ClearAtlas(f)
          pcall(pfUI.api.StripTextures, f, true, "BACKGROUND")
          pcall(f.SetBackdropColor, f, 0, 0, 0, 0)
        end
      end
      if f.GetChildren then
        for _, c in ipairs({ f:GetChildren() }) do walk(c, depth + 1) end
      end
    end
    walk(element, 0)
  end

  -- 让 SettingsPanel 可拖动：ClassicAPI 内嵌复刻窗口默认没注册拖动。
  local function MakeDraggable(panel)
    if not panel or panel.pfCapiDrag then return end
    panel.pfCapiDrag = true
    panel:SetMovable(true)
    panel:EnableMouse(true)
    panel:RegisterForDrag("LeftButton")
    panel:SetScript("OnDragStart", function() this:StartMoving() end)
    panel:SetScript("OnDragStop", function() this:StopMovingOrSizing() end)
  end

  -- 皮肤主窗口 + 静态控件（标签页 / 按钮 / 搜索框），只在首次显示时做一次。
  local function SkinPanel()
    local panel = _G.SettingsPanel
    if not panel or panel.pfCapiPanel then return end
    panel.pfCapiPanel = true

    pcall(pfUI.api.StripTextures, panel)
    pcall(pfUI.api.CreateBackdrop, panel, nil, true)
    MakeDraggable(panel)

    local ns = panel.NineSlice
    if ns and ns.Text then
      pcall(ns.Text.SetFont, ns.Text, pfUI.font_default, pfUI_config.global.font_size, "OUTLINE")
      ns.Text:SetTextColor(1, 1, 1, 1)
    end

    if panel.GameTab then pcall(pfUI.api.SkinTab, panel.GameTab) end
    if panel.AddOnsTab then pcall(pfUI.api.SkinTab, panel.AddOnsTab) end

    if panel.ClosePanelButton then
      pcall(pfUI.api.SkinCloseButton, panel.ClosePanelButton, panel, -6, -4)
    end

    SkinPanelButton(panel.CloseButton)
    SkinPanelButton(panel.ApplyButton)

    if panel.SearchBox then
      pcall(pfUI.api.StripTextures, panel.SearchBox)
      pcall(pfUI.api.CreateBackdrop, panel.SearchBox)
      if panel.SearchBox.SetFont then
        pcall(panel.SearchBox.SetFont, panel.SearchBox, pfUI.font_default, pfUI_config.global.font_size, "OUTLINE")
      end
    end
  end

  -- ⛔ 关键：注册 element acquire 回调 + 立即皮肤化已渲染 element。
  --   ScrollBox:EnumerateFrames()/ForEachFrame() 是枚举池化 element 的唯一官方入口。
  local function HookScrollBox(list)
    if not list or list.pfCapiList then return end
    list.pfCapiList = true
    local sb = list.ScrollBox
    if not sb then return end

    -- 皮肤化滚动条：多路探测定位 ScrollBar（retail GetScrollBar / 字段名 / 子链递归 /
    --   ⛔ 字段树 pairs 递归——滚动条是 parentKey 字段挂载，GetChildren 枚举不到）。
    local function skinScrollbar()
      -- 皮肤化单个 ScrollBar
      local function skinOneBar(bar)
        if not bar or bar.pfCapiSkin then return end
        bar.pfCapiSkin = true
        local nm = ""
        if bar.GetName then
          local okn, n = pcall(bar.GetName, bar)
          if okn then nm = n or "" end
        end
        if nm ~= "" and _G[nm .. "ScrollUpButton"] then
          -- 有名字的 1.12 原生滚动条（带 ScrollUpButton/ScrollDownButton）→ pfUI 一步到位
          pcall(pfUI.api.SkinScrollbar, bar)
        else
          -- 匿名/现代滚动条：清原生纹理 + 灰白化 thumb
          pcall(pfUI.api.StripTextures, bar)
          local thumb = bar.GetThumbTexture and bar:GetThumbTexture()
          if thumb then
            pcall(thumb.SetTexture, thumb, 0.8, 0.8, 0.8, 0.8)
          end
        end
      end

      -- ⛔ Frame 型滚动条（ClassicAPI 复刻）：滚动条本体是匿名 Frame，不是 ScrollBar 类型，
      --   SkinScrollbar 依赖的 GetName/GetThumbTexture/全局箭头名全失效。
      --   递归字段+子链：Button（箭头）灰白化+套底板，Texture（thumb/轨道）灰白化。
      local function skinBarFrame(bar)
        if not bar then return end
        -- ⛔ 结构可能延迟初始化：关键字段没就绪就等下次（OnShow 兜底会重跑）。
        --   ⛔ v1.23.9 起 ClassicAPI 去掉了 Background 字段（=nil），守卫里不能再硬性要求它，
        --     否则整段皮肤被跳过。Background 本就可选（clearTrack 对 nil 有保护）。
        if not (bar.Back and bar.Forward and bar.Track and bar.Track.Thumb) then
          if not bar.pfCapiDiag then
            bar.pfCapiDiag = true
            local keys = {}
            pcall(function()
              for k in pairs(bar) do
                if type(k) == "string" then table.insert(keys, k) end
              end
            end)
            say("滚动条字段未就绪 Back=" .. tostring(bar.Back)
              .. " Forward=" .. tostring(bar.Forward)
              .. " Track=" .. tostring(bar.Track)
              .. " Thumb=" .. tostring(bar.Track and bar.Track.Thumb)
              .. " Background=" .. tostring(bar.Background)
              .. " 现有字段={" .. table.concat(keys, ",") .. "}")
          end
          return
        end

        -- ⛔ 轨道背景清理：每次 skinScrollbar 调用都执行（ClassicAPI 可能滚动/OnShow 时
        --    重新 Show 轨道纹理或重设 backdrop，一次性守卫清不干净）。用户已确认删除
        --    轨道黑色背景，只留 thumb + 箭头。Background 比 Track/Thumb 宽，thumb 在
        --    黑色背景里不居中，所以干脆不留背景。
        local function clearTrack(f)
          if not f then return end
          -- Hide + 透明化字段纹理（Begin/Middle/End 九宫格）。轨道是文件贴图
          --   UI-Character-ScrollBar（非 atlas），SetVertexColor(0,0,0,0) 让它即使被
          --   ClassicAPI 滚动/OnShow 重新 Show 出来也保持透明，根治「还是一样的」。
          for _, k in ipairs({ "Begin", "Middle", "End" }) do
            if f[k] then
              if f[k].Hide then pcall(f[k].Hide, f[k]) end
              if f[k].SetVertexColor then pcall(f[k].SetVertexColor, f[k], 0, 0, 0, 0) end
            end
          end
          -- Hide + 透明化所有 GetRegions 纹理（含不在字段里的轨道背景）
          if f.GetRegions then
            for _, r in ipairs({ f:GetRegions() }) do
              if r then
                if r.Hide then pcall(r.Hide, r) end
                if r.SetVertexColor then pcall(r.SetVertexColor, r, 0, 0, 0, 0) end
              end
            end
          end
          -- 清 backdrop（原生 SetBackdrop + 非 legacy 子帧）
          pcall(f.SetBackdrop, f, nil)
          if f.backdrop then pcall(f.backdrop.Hide, f.backdrop) end
        end
        clearTrack(bar.Background)
        clearTrack(bar.Track)
        -- ⛔ 顶层滚动条 frame 本体 + 其 registeredScrollBox 也可能带暗底 backdrop（全高黑条）。
        --    之前只清 Background/Track 两个子 frame，漏了顶层 frame 自己的 backdrop/纹理。
        --    GetRegions() 只返回直接挂在本 frame 的纹理，不会误伤子 frame（Background 等）。
        clearTrack(bar)
        if bar.registeredScrollBox then clearTrack(bar.registeredScrollBox) end

        -- 滑动条整体左移（用户要求）。读原始锚点，x 偏移固定减 SHIFT。
        --   原始偏移只记一次；之后每次 skinScrollbar 都重设到 origX-SHIFT，
        --   防 ClassicAPI 滚动/OnShow 重新 SetPoint 把位置顶回去（幂等）。
        local SHIFT = 6
        if bar.GetPoint then
          if bar.pfCapiOrigPts == nil then
            bar.pfCapiOrigPts = {}
            local n = 1
            if bar.GetNumPoints then
              local okn, nn = pcall(bar.GetNumPoints, bar)
              if okn and nn and nn > 0 then n = nn end
            end
            for i = 1, n do
              local okg, pt, relTo, relPt, xOfs, yOfs = pcall(bar.GetPoint, bar, i)
              if okg and pt then
                table.insert(bar.pfCapiOrigPts, { pt, relTo, relPt, xOfs or 0, yOfs or 0 })
              end
            end
          end
          if table.getn(bar.pfCapiOrigPts) > 0 then
            pcall(bar.ClearAllPoints, bar)
            for _, p in ipairs(bar.pfCapiOrigPts) do
              pcall(bar.SetPoint, bar, p[1], p[2], p[3], p[4] - SHIFT, p[5])
            end
          end
        end

        -- 箭头：Back=上 / Forward=下，金色菱形在 .Texture（常态）与 .Overlay（高亮）两个
        --   atlas 纹理里（诊断确认 atlas=UI-ScrollBar-ClassicScrollUpButton-Up 等，
        --   SetVertexColor 对 atlas 无效）。Hide 原生 atlas + 自建灰白箭头 + 底板。
        local function skinArrow(btn, dir)
          if not btn or btn.pfCapiArrow then return end
          btn.pfCapiArrow = true
          if btn.Texture then pcall(btn.Texture.Hide, btn.Texture) end
          if btn.Overlay then pcall(btn.Overlay.Hide, btn.Overlay) end
          SkinBox(btn)
          if not btn.pfArrow and btn.CreateTexture and pfUI.media and pfUI.media["img:" .. dir] then
            btn.pfArrow = btn:CreateTexture(nil, "ARTWORK")
            if btn.pfArrow then
              pcall(btn.pfArrow.SetPoint, btn.pfArrow, "TOPLEFT", btn, "TOPLEFT", 3, -3)
              pcall(btn.pfArrow.SetPoint, btn.pfArrow, "BOTTOMRIGHT", btn, "BOTTOMRIGHT", -3, 3)
              pcall(btn.pfArrow.SetTexture, btn.pfArrow, pfUI.media["img:" .. dir])
              pcall(btn.pfArrow.SetVertexColor, btn.pfArrow, 0.8, 0.8, 0.8, 1)
            end
          end
        end
        skinArrow(bar.Back, "up")
        skinArrow(bar.Forward, "down")

        -- 滑块：原生 thumbTexture 是 UI-ScrollBar-Knob（金属渐变文件贴图），SetVertexColor
        --   只调色、金属渐变还在（看着还是原生）。对齐 pfUI：Hide 原生 knob + 自建扁平灰白。
        if bar.Track and bar.Track.Thumb and not bar.Track.Thumb.pfCapiThumb then
          local th = bar.Track.Thumb
          th.pfCapiThumb = true
          if th.thumbTexture then pcall(th.thumbTexture.Hide, th.thumbTexture) end
          for _, k in ipairs({ "Begin", "Middle", "End" }) do
            if th[k] and th[k].Hide then pcall(th[k].Hide, th[k]) end
          end
          if th.CreateTexture then
            th.pfThumbTex = th:CreateTexture(nil, "ARTWORK")
            if th.pfThumbTex then
              pcall(th.pfThumbTex.SetTexture, th.pfThumbTex, 0.8, 0.8, 0.8, 0.8)
              pcall(th.pfThumbTex.SetPoint, th.pfThumbTex, "TOPLEFT", th, "TOPLEFT", 1, -1)
              pcall(th.pfThumbTex.SetPoint, th.pfThumbTex, "BOTTOMRIGHT", th, "BOTTOMRIGHT", -1, 1)
            end
          end
        end
      end

      -- 1) retail ScrollBox:GetScrollBar()
      if sb.GetScrollBar then
        local okb, b = pcall(sb.GetScrollBar, sb)
        if okb and b and b.GetObjectType then skinOneBar(b) end
      end
      -- 2) sb 上的常见字段名
      for _, k in ipairs({ "ScrollBar", "scrollBar", "Scrollbar", "scrollbar" }) do
        local v = sb[k]
        if v and v.GetObjectType then skinOneBar(v) end
      end
      -- 3) 子链递归（GetChildren）找 ScrollBar/Slider
      local function findBarByKids(f, depth)
        if not f or depth > 5 then return nil end
        local ot = nil
        if f.GetObjectType then
          local oko, t = pcall(f.GetObjectType, f)
          if oko then ot = t end
        end
        if ot == "ScrollBar" or ot == "Slider" then return f end
        if f.GetChildren then
          for _, c in ipairs({ f:GetChildren() }) do
            local r = findBarByKids(c, depth + 1)
            if r then return r end
          end
        end
        return nil
      end
      skinOneBar(findBarByKids(sb, 0))

      -- 4) 字段树 pairs 递归：滚动条/滚动框是 parentKey 字段挂载的
      local function skinByFields(root, depth, visited)
        if not root or depth > 5 then return end
        visited = visited or {}
        if visited[root] then return end
        visited[root] = true
        local ok = pcall(function()
          for k, v in pairs(root) do
            if type(v) == "table" and v.GetObjectType then
              local oko, ot = pcall(v.GetObjectType, v)
              if oko then
                if ot == "ScrollBar" then
                  skinOneBar(v)
                elseif ot == "ScrollFrame" then
                  -- ScrollFrame 的滚动条：字段 .ScrollBar 或全局 name.."ScrollBar"
                  local bar = v.ScrollBar
                  if not bar and v.GetName then
                    local okn2, nm2 = pcall(v.GetName, v)
                    if okn2 and nm2 and nm2 ~= "" then bar = _G[nm2 .. "ScrollBar"] end
                  end
                  if bar then skinOneBar(bar) end
                  skinByFields(v, depth + 1, visited)
                elseif ot == "Frame" then
                  skinByFields(v, depth + 1, visited)
                end
              end
            end
          end
        end)
      end
      skinByFields(sb, 0)
      skinByFields(list, 0)
      skinByFields(_G.SettingsPanel, 0)

      -- 5) Frame 型滚动条：list.ScrollBar / sb.registeredScrollBar（ClassicAPI 复刻，匿名 Frame）
      skinBarFrame(list.ScrollBar)
      skinBarFrame(sb.registeredScrollBar)
    end
    skinScrollbar()
    -- ⛔ 延迟重试：滚动条子元素（Thumb/Back/Forward）可能在面板 OnShow 之后才延迟创建，
    --    OnShow 兜底赶不上。用 C_Timer.After 在 1s/3s 后再跑（幂等，有 pfCapiSkin 守卫）。
    if _G.C_Timer and _G.C_Timer.After then
      _G.C_Timer.After(1, function() pcall(skinScrollbar) end)
      _G.C_Timer.After(3, function() pcall(skinScrollbar) end)
    end

    -- 官方回调：每次 element 被 acquire（创建/复用）时套皮肤。
    if _G.ScrollUtil and _G.ScrollUtil.AddAcquiredFrameCallback then
      pcall(_G.ScrollUtil.AddAcquiredFrameCallback, sb, function(o, frame, elementData, new)
        SkinElement(frame)
      end, list, true)
    end

    -- 兜底：立即遍历已渲染的 element 套一遍。
    -- ⛔ EnumerateFrames() 在这个 ClassicAPI 版本里返回的迭代器内部报 ipairs nil，
    --   改用 ForEachFrame(func)（把每个 frame 传给回调，更健壮）。
    local function skinExisting()
      if sb.ForEachFrame then
        pcall(sb.ForEachFrame, sb, function(frame)
          SkinElement(frame)
        end)
      elseif sb.EnumerateFrames then
        -- 降级：老版本只有 EnumerateFrames，尝试包 pcall 逐帧
        local ok, iter = pcall(sb.EnumerateFrames, sb)
        if ok and iter then
          pcall(function()
            for frame in iter do
              SkinElement(frame)
            end
          end)
        end
      end
    end
    skinExisting()
    -- 分类切换会导致 element 重新渲染，用 OnShow 反复兜底（幂等，有 pfCapiElem 守卫）。
    list.pfCapiSkinExisting = skinExisting
    -- 滚动条可能延迟创建，同样挂到 list 上供 OnShow 反复兜底。
    list.pfCapiSkinScrollbar = skinScrollbar
  end

  -- 面板显示时：皮肤主窗口 + 左侧分类项 + 右侧「默认设置」按钮 + 设置项 element。
  local function SkinSettingsList()
    local panel = _G.SettingsPanel
    if not panel then return end
    SkinPanel()

    local list = panel.Container and panel.Container.SettingsList
    if list then
      HookScrollBox(list)
      if list.Header and list.Header.DefaultsButton then
        SkinPanelButton(list.Header.DefaultsButton)
      end
      if list.pfCapiSkinExisting then
        pcall(list.pfCapiSkinExisting)
      end
      if list.pfCapiSkinScrollbar then
        pcall(list.pfCapiSkinScrollbar)
      end
    end

    if panel.CategoryList then
      local function skinCats(f, depth)
        if not f or depth > 3 then return end
        if f.GetChildren then
          for _, c in ipairs({ f:GetChildren() }) do
            if c and c.GetObjectType and c:GetObjectType() == "Button" and c.Label then
              SkinCategoryButton(c)
            end
            skinCats(c, depth + 1)
          end
        end
      end
      skinCats(panel.CategoryList, 0)
    end
  end

  -- 等待 ClassicAPI 的 SettingsPanel 出现（embed addon 加载后才有）。
  local lurker = CreateFrame("Frame", nil)
  lurker:RegisterEvent("ADDON_LOADED")
  lurker:RegisterEvent("PLAYER_ENTERING_WORLD")
  lurker:SetScript("OnEvent", function()
    if not _G.SettingsPanel then return end
    SkinPanel()
    -- hook OnShow：手动链式（HookScript 是 pfUI env 全局、标准环境裸调会 nil）
    local sp = _G.SettingsPanel
    local okPrev, prev = pcall(sp.GetScript, sp, "OnShow")
    if okPrev then
      pcall(sp.SetScript, sp, "OnShow", function(...)
        if prev then prev(...) end
        SkinSettingsList()
      end)
    end
    lurker:UnregisterAllEvents()
  end)

  say("ClassicAPI 设置面板皮肤已就绪（ScrollBox element 回调 + 静态皮肤）")
end)
