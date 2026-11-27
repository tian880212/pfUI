-- Compatibility layer to use castbars provided by SuperWoW:
-- https://github.com/balakethelock/SuperWoW

-- DLL Status Check Command (always available)
SLASH_PFDLLSTATUS1 = "/pfdll"
SlashCmdList["PFDLLSTATUS"] = function()
  local chat = DEFAULT_CHAT_FRAME
  chat:AddMessage("|cff33ffccpfUI|r: DLL Status Check")

  -- SuperWoW
  if SUPERWOW_VERSION then
    chat:AddMessage("  |cff00ff00SuperWoW|r: v" .. tostring(SUPERWOW_VERSION))
  elseif SpellInfo or SetAutoloot then
    chat:AddMessage("  |cffffff00SuperWoW|r: Detected (old version)")
  else
    chat:AddMessage("  |cffff0000SuperWoW|r: Not detected")
  end

  -- Nampower
  if GetNampowerVersion then
    chat:AddMessage("  |cff00ff00Nampower|r: v" .. tostring(GetNampowerVersion()))
  else
    chat:AddMessage("  |cffff0000Nampower|r: Not detected")
  end

  -- ClassicAPI
  if pfUI.api.HasClassicAPI() then
    chat:AddMessage("  |cff00ff00ClassicAPI|r: Detected")
  else
    chat:AddMessage("  |cffff0000ClassicAPI|r: Not detected")
  end

  -- Check if castbar exists for indicator positioning
  if pfUI.castbar and pfUI.castbar.player then
    chat:AddMessage("  |cff00ff00Castbar|r: Available for indicator anchoring")
  else
    chat:AddMessage("  |cffffff00Castbar|r: Not available (indicators use fallback position)")
  end

  -- Check indicator frames
  if pfUI.uf and pfUI.uf.target then
    chat:AddMessage("  |cff00ff00Target frame|r: exists")
  else
    chat:AddMessage("  |cffff0000Target frame|r: NOT found")
  end
end

-- 团队框架 debuff 诊断（临时）：实机打印 raidN 的 debuff 数据链，二分「数据层 vs 渲染层」。
-- 用法：/pfraiddebuff [N]  （默认 N=1，即 raid1）
SLASH_PFRAIDDEBUFF1 = "/pfraiddebuff"
SlashCmdList["PFRAIDDEBUFF"] = function(msg)
  local chat = DEFAULT_CHAT_FRAME
  local n = tonumber(msg) or 1
  local unit = "raid" .. n

  chat:AddMessage("|cff33ffccpfUI|r: raid debuff 诊断 -> " .. unit)

  -- 1) 单位是否存在 + GUID
  if not UnitExists(unit) then
    chat:AddMessage("  |cffff0000" .. unit .. " 不存在|r（不在队伍/团队里？）")
    return
  end
  local guid = GetUnitGUID and GetUnitGUID(unit)
  chat:AddMessage("  单位存在，GUID=" .. tostring(guid))

  -- 2) 原生 UnitDebuff 返回（1.12 对 raidN 通常全 nil）
  local nativeCount = 0
  for i = 1, 8 do
    local tex, cnt, dt = UnitDebuff(unit, i)
    if tex then
      nativeCount = nativeCount + 1
      if nativeCount <= 3 then
        chat:AddMessage("  原生 UnitDebuff(" .. unit .. "," .. i .. ")=" .. tostring(tex)
          .. " 层=" .. tostring(cnt)
          .. " dtype=" .. tostring(dt) .. "(" .. type(dt) .. ")")
      end
    end
  end
  chat:AddMessage("  原生 UnitDebuff 非空槽数 = " .. nativeCount .. "/8")

  -- 2.5) GetUnitField 原始返回值（区分「返回 nil」vs「数组但 33-48 全空」）
  if GetUnitField and guid then
    local aur = GetUnitField(guid, "aura")
    chat:AddMessage("  GetUnitField(aura) type=" .. type(aur))
    if type(aur) == "table" then
      local filled = 0
      local first = nil
      for s = 1, 48 do
        local sid = aur[s]
        if sid and tonumber(sid) and tonumber(sid) > 0 then
          filled = filled + 1
          if not first then first = s end
        end
      end
      chat:AddMessage("  aura 数组非空槽数=" .. filled .. " 首个非空槽=" .. tostring(first))
      -- 打印 33-48 减益区原始内容
      local db = {}
      for s = 33, 48 do
        local sid = aur[s]
        if sid and tonumber(sid) and tonumber(sid) > 0 then
          db[table.getn(db) + 1] = s .. ":" .. tostring(sid)
        end
      end
      chat:AddMessage("  减益区(33-48)=" .. (table.getn(db) > 0 and table.concat(db, " ") or "(空)"))
      -- 打印 1-32 buff 区每个光环，用 ClassifyAuraSlot（含 auraFlags 标志位 0x8=减益）判定，
      -- 确认 debuff 是否混在 1-32 区（Turtle 服槽位布局不标准）。
      local lb2 = pfUI.api and pfUI.api.libdebuff
      local clsFn = lb2 and lb2.ClassifyAuraSlot
      local nameFn = GetSpellRecField
      -- 取 auraFlags，按槽解码判减益位（权威客户端标志，与槽位无关）
      local oflags = GetUnitField and GetUnitField(guid, "auraFlags")
      local getFlag = lb2 and lb2.GetSlotFlag
      local parts = {}
      local dbParts = {}
      for s = 1, 32 do
        local sid = aur[s]
        if sid and tonumber(sid) and tonumber(sid) > 0 then
          local nm = nameFn and nameFn(tonumber(sid), "name") or "?"
          local fl = getFlag and getFlag(oflags, s)
          local flagTxt = fl and string.format("0x%X", fl) or "-"
          local isDbf = false
          if clsFn then
            isDbf = clsFn(lb2, guid, s, tonumber(sid), nil, fl)
          end
          local tag = isDbf and "减益" or "增益"
          parts[table.getn(parts) + 1] = s .. ":" .. tostring(sid) .. "[" .. tag .. "|位=" .. flagTxt .. "]"
          if isDbf then
            dbParts[table.getn(dbParts) + 1] = s .. ":" .. tostring(sid) .. "=" .. nm
          end
        end
      end
      chat:AddMessage("  buff区(1-32)=" .. (table.getn(parts) > 0 and table.concat(parts, " ") or "(空)"))
      chat:AddMessage("  buff区·判为减益的=" .. (table.getn(dbParts) > 0 and table.concat(dbParts, " ") or "(无)"))
    end
  else
    chat:AddMessage("  |cffff0000GetUnitField 缺失或 GUID 为 nil|r")
  end

  -- 3) libdebuff 兜底（GetDebuffSlotEntry）
  local lb = pfUI.api and pfUI.api.libdebuff
  if not lb then
    chat:AddMessage("  |cffff0000libdebuff 未挂到 pfUI.api|r")
    return
  end
  if not lb.GetDebuffSlotEntry then
    chat:AddMessage("  |cffff0000libdebuff.GetDebuffSlotEntry 缺失|r")
    return
  end
  local lbCount = 0
  for i = 1, 24 do
    local ent = lb:GetDebuffSlotEntry(unit, i)
    if ent then
      lbCount = lbCount + 1
      if lbCount <= 5 then
        chat:AddMessage("  libdebuff 槽" .. i .. " spellId=" .. tostring(ent.spellId)
          .. " 名=" .. tostring(ent.spellName)
          .. " 纹理=" .. tostring(ent.texture)
          .. " 层=" .. tostring(ent.stacks))
      end
    end
  end
  chat:AddMessage("  libdebuff 兜底条目数 = " .. lbCount)

  -- 4) 团队框 debuff 图标帧的实际状态（渲染层）
  local frame = pfUI.uf and pfUI.uf.raid and pfUI.uf.raid[n]
  if not frame then
    chat:AddMessage("  |cffff0000pfUI.uf.raid[" .. n .. "] 帧不存在|r")
    return
  end
  chat:AddMessage("  框架 " .. tostring(frame:GetName())
    .. " label=" .. tostring(frame.label) .. " id=" .. tostring(frame.id))
  if not frame.debuffs then
    chat:AddMessage("  |cffff0000框架 debuffs 表为 nil（config.debuffs=off？）|r")
  else
    local shown = 0
    for i = 1, 8 do
      if frame.debuffs[i] then
        local d = frame.debuffs[i]
        local isShown = d:IsShown()
        local tex = d.texture and d.texture:GetTexture()
        local lvl = d:GetFrameLevel()
        local alpha = d:GetAlpha()
        local texAlpha = d.texture and d.texture:GetAlpha()
        -- 边框颜色 + 纹理顶点色：定位「边框变灰白 / 图案发暗」的着色根因
        local br, bg, bb, ba
        if d.backdrop then
          br, bg, bb, ba = d.backdrop:GetBackdropBorderColor()
        end
        local vr, vg, vb, va = d.texture and d.texture:GetVertexColor()
        if isShown then shown = shown + 1 end
        chat:AddMessage("  debuffs[" .. i .. "] shown=" .. tostring(isShown)
          .. " tex=" .. tostring(tex)
          .. " frameLevel=" .. tostring(lvl)
          .. " alpha=" .. tostring(alpha)
          .. " texAlpha=" .. tostring(texAlpha)
          .. " parent=" .. tostring(d:GetParent() and d:GetParent():GetName()))
        if isShown then
          chat:AddMessage("    -> 边框色=" .. tostring(br) .. "," .. tostring(bg) .. "," .. tostring(bb) .. "," .. tostring(ba)
            .. " 纹理顶点色=" .. tostring(vr) .. "," .. tostring(vg) .. "," .. tostring(vb) .. "," .. tostring(va)
            .. " 纹理层=" .. tostring(d.texture and d.texture:GetDrawLayer()))
        end
      end
    end
    chat:AddMessage("  框架 debuff 图标显示数 = " .. shown)
    chat:AddMessage("  config.debuffs=" .. tostring(frame.config and frame.config.debuffs)
      .. " debufflimit=" .. tostring(frame.config and frame.config.debufflimit))

    -- 5) 层级对照：谁盖住了 debuff 图标（都是 frame 的子帧，看各自 level 与 strata）
    local function lvl(name, obj)
      if not obj then return name .. "=nil" end
      return name .. " lvl=" .. tostring(obj:GetFrameLevel())
        .. " strata=" .. tostring(obj:GetFrameStrata())
        .. " alpha=" .. tostring(obj:GetAlpha())
    end
    chat:AddMessage("  [层级对照]")
    chat:AddMessage("    " .. lvl("frame", frame))
    chat:AddMessage("    " .. lvl("hp", frame.hp))
    if frame.hp then chat:AddMessage("    " .. lvl("hp.bar", frame.hp.bar)) end
    chat:AddMessage("    " .. lvl("power", frame.power))
    if frame.power then chat:AddMessage("    " .. lvl("power.bar", frame.power.bar)) end
    chat:AddMessage("    " .. lvl("texts", frame.texts))
    if frame.debuffs and frame.debuffs[1] then
      chat:AddMessage("    " .. lvl("debuffs[1]", frame.debuffs[1]))
      if frame.debuffs[1].texture then
        chat:AddMessage("    debuffs[1].texture strata=" .. tostring(frame.debuffs[1].texture:GetDrawLayer()))
      end
    end
    if frame.buffs and frame.buffs[1] then
      chat:AddMessage("    " .. lvl("buffs[1]", frame.buffs[1]))
    end

    -- 6) SetFrameLevel 映射探测：临时设几个值读回 GetFrameLevel，摸清 ClassicAPI 下的层级规则
    --   （设完立即恢复原值，不污染显示状态）。用于确定 debuff 图标要设多少才能盖过血条。
    if frame.debuffs and frame.debuffs[1] and frame.hp and frame.hp.bar then
      local d1 = frame.debuffs[1]
      local origLvl = d1:GetFrameLevel()
      local hpBarLvl = frame.hp.bar:GetFrameLevel()
      local baseLvl = frame:GetFrameLevel()
      chat:AddMessage("  [层级映射探测] 父帧lvl=" .. tostring(baseLvl)
        .. " 血条hp.bar lvl=" .. tostring(hpBarLvl)
        .. " debuffs[1]当前lvl=" .. tostring(origLvl))
      local probes = { baseLvl, baseLvl + 8, baseLvl + 12, baseLvl + 16, baseLvl + 20, baseLvl + 24 }
      local out = {}
      for pi = 1, table.getn(probes) do
        local pv = probes[pi]
        d1:SetFrameLevel(pv)
        local got = d1:GetFrameLevel()
        out[table.getn(out) + 1] = pv .. "->" .. tostring(got)
      end
      chat:AddMessage("    映射(SetFrameLevel->GetFrameLevel): " .. table.concat(out, "  "))
      d1:SetFrameLevel(origLvl)
      chat:AddMessage("    已恢复原值 " .. tostring(origLvl))

      -- 7) 决定性实验：定位「SetFrameLevel(12) 为何最终变成 8」
      --   a. SetFrameLevel(12) 读回，确认运行时设 12 是否有效
      --   b. SetNormalTexture(nil) 后读回，验证 Button 的 normal 纹理清除是否重置 level
      --   c. 再次 SetFrameLevel(12) 读回，确认能否稳定设回 12
      d1:SetFrameLevel(12)
      local vA = d1:GetFrameLevel()
      d1:SetNormalTexture(nil)
      local vB = d1:GetFrameLevel()
      d1:SetFrameLevel(12)
      local vC = d1:GetFrameLevel()
      chat:AddMessage("  [12为何变8实验] SetFrameLevel(12)后=" .. tostring(vA)
        .. " 再SetNormalTexture(nil)后=" .. tostring(vB)
        .. " 再SetFrameLevel(12)后=" .. tostring(vC))
      d1:SetFrameLevel(origLvl)
      chat:AddMessage("    已恢复原值 " .. tostring(origLvl))
    end
  end
end

pfUI:RegisterModule("superwow", "vanilla", function ()
  if SetAutoloot and SpellInfo and not SUPERWOW_VERSION then
    -- Turn every enchanting link that we create in the enchanting frame,
    -- from "spell:" back into "enchant:". The enchant-version is what is
    -- used by all unmodified game clients. This is required to generate
    -- usable links for everyone from the enchant frame while having SuperWoW.
    local HookGetCraftItemLink = GetCraftItemLink
    _G.GetCraftItemLink = function(index)
      local link = HookGetCraftItemLink(index)
      return string.gsub(link, "spell:", "enchant:")
    end

    -- Convert every enchanting link that we receive into a
    -- spell link, as for some reason SuperWoW can't handle
    -- enchanting links at all and requires it to be a spell.
    local HookSetItemRef = SetItemRef
    _G.SetItemRef = function(link, text, button)
      link = string.gsub(link, "enchant:", "spell:")
      HookSetItemRef(link, text, button)
    end

    local HookGameTooltipSetHyperlink = GameTooltip.SetHyperlink
    _G.GameTooltip.SetHyperlink = function(self, link)
      link = string.gsub(link, "enchant:", "spell:")
      HookGameTooltipSetHyperlink(self, link)
    end

    DEFAULT_CHAT_FRAME:AddMessage("|cffffffaaAn old version of SuperWoW was detected. Please consider updating:")
    DEFAULT_CHAT_FRAME:AddMessage("-> https://github.com/balakethelock/SuperWoW/releases/")
  end

  if SUPERWOW_VERSION == "1.5" then
    QueueFunction(function()
      local pfCombatText_AddMessage = _G.CombatText_AddMessage
      _G.CombatText_AddMessage = function(message, a, b, c, d, e, f)
        local match, _, hex = string.find(message, ".+ %[(0x.+)%]")
        if hex and UnitName(hex) then
          message = string.gsub(message, hex, UnitName(hex))
        end

        pfCombatText_AddMessage(message, a, b, c, d, e, f)
      end
    end)
  end

  -- TrackUnit API for adding group members to minimap
  -- Tracks friendly units on the minimap for easier group coordination
  if TrackUnit and C.unitframes.track_group == "1" then
    local trackFrame = CreateFrame("Frame")
    trackFrame:RegisterEvent("PARTY_MEMBERS_CHANGED")
    trackFrame:RegisterEvent("RAID_ROSTER_UPDATE")
    trackFrame:RegisterEvent("PLAYER_ENTERING_WORLD")
    trackFrame:RegisterEvent("PLAYER_LOGOUT")

    trackFrame:SetScript("OnEvent", function()
      -- Handle shutdown to prevent crash 132
      if event == "PLAYER_LOGOUT" then
        this:UnregisterAllEvents()
        this:SetScript("OnEvent", nil)
        return
      end

      -- Track party members
      for i = 1, 4 do
        local unit = "party" .. i
        if UnitExists(unit) and UnitIsConnected(unit) then
          pcall(TrackUnit, unit)
        end
      end

      -- Track raid members
      for i = 1, 40 do
        local unit = "raid" .. i
        if UnitExists(unit) and UnitIsConnected(unit) and not UnitIsUnit(unit, "player") then
          pcall(TrackUnit, unit)
        end
      end
    end)
  end

  -- Raid Marker Targeting API
  -- Allows targeting units by raid marker ("mark1" to "mark8")
  if SUPERWOW_VERSION then
    pfUI.api.GetMarkedUnit = function(markIndex)
      local markUnit = "mark" .. markIndex
      if UnitExists(markUnit) then
        return markUnit
      end
      return nil
    end

    pfUI.api.TargetMark = function(markIndex)
      local markUnit = "mark" .. markIndex
      if UnitExists(markUnit) then
        TargetUnit(markUnit)
        return true
      end
      return false
    end

    -- Get owner of pet/totem using "owner" suffix
    pfUI.api.GetUnitOwner = function(unit)
      local ownerUnit = unit .. "owner"
      if UnitExists(ownerUnit) then
        return UnitName(ownerUnit), ownerUnit
      end
      return nil
    end
  end

  -- Clickthrough Mode API
  -- Allows clicking through corpses to loot underneath
  if Clickthrough then
    pfUI.api.SetClickthrough = function(enabled)
      Clickthrough(enabled and 1 or 0)
    end

    pfUI.api.GetClickthrough = function()
      return Clickthrough() == 1
    end

    pfUI.api.ToggleClickthrough = function()
      local current = Clickthrough()
      Clickthrough(current == 1 and 0 or 1)
      return Clickthrough() == 1
    end

    -- Add slash command for clickthrough toggle
    SLASH_PFCLICKTHROUGH1 = "/clickthrough"
    SLASH_PFCLICKTHROUGH2 = "/ct"
    SlashCmdList["PFCLICKTHROUGH"] = function()
      local enabled = pfUI.api.ToggleClickthrough()
      DEFAULT_CHAT_FRAME:AddMessage("|cff33ffccpfUI|r: Clickthrough mode " .. (enabled and "|cff00ff00enabled|r" or "|cffff0000disabled|r"))
    end
  end

  -- Autoloot Control API
  if SetAutoloot then
    pfUI.api.SetAutoloot = function(enabled)
      SetAutoloot(enabled and 1 or 0)
    end

    pfUI.api.GetAutoloot = function()
      return SetAutoloot() == 1
    end

    pfUI.api.ToggleAutoloot = function()
      local current = SetAutoloot()
      SetAutoloot(current == 1 and 0 or 1)
      return SetAutoloot() == 1
    end
  end

  -- GetPlayerBuffID wrapper
  if GetPlayerBuffID then
    pfUI.api.GetPlayerBuffSpellId = function(buffIndex)
      return GetPlayerBuffID(buffIndex)
    end
  end

  -- CombatLogAdd wrapper for logging
  if CombatLogAdd then
    pfUI.api.LogToCombatLog = function(text, raw)
      CombatLogAdd(text, raw and 1 or nil)
    end
  end

  -- Local Raid Markers (marks only visible to self)
  if SetRaidTarget then
    local origSetRaidTarget = SetRaidTarget
    pfUI.api.SetLocalRaidTarget = function(unit, index)
      origSetRaidTarget(unit, index, "local")
    end
  end

  -- Enhanced GetContainerItemInfo for charges
  -- SuperWoW returns charges as negative numbers
  pfUI.api.GetItemCharges = function(bag, slot)
    local texture, count = GetContainerItemInfo(bag, slot)
    if count and count < 0 then
      return math.abs(count) -- Return positive charge count
    end
    return nil -- Not a charged item
  end

  -- Weapon Enchant Info on other players
  if GetWeaponEnchantInfo then
    local origGetWeaponEnchantInfo = GetWeaponEnchantInfo
    pfUI.api.GetUnitWeaponEnchants = function(unit)
      if unit and unit ~= "player" then
        local mhName, ohName = GetWeaponEnchantInfo(unit)
        return {
          mainHand = mhName,
          offHand = ohName,
        }
      else
        local hasMainHandEnchant, mainHandExpiration, mainHandCharges, hasOffHandEnchant, offHandExpiration, offHandCharges = origGetWeaponEnchantInfo()
        return {
          mainHand = hasMainHandEnchant and true or false,
          mainHandExpiration = mainHandExpiration,
          mainHandCharges = mainHandCharges,
          offHand = hasOffHandEnchant and true or false,
          offHandExpiration = offHandExpiration,
          offHandCharges = offHandCharges,
        }
      end
    end
  end

  -- Enhance libcast with SuperWoW data for NPCs and other players
  -- Player casts use SPELLCAST_* events for proper pushback handling
  -- This part is only active when SuperWoW is loaded
  if SUPERWOW_VERSION then
    local supercast = CreateFrame("Frame")
    local playerGuid = nil

    supercast:RegisterEvent("PLAYER_ENTERING_WORLD")
    supercast:RegisterEvent("UNIT_CASTEVENT")
    supercast:RegisterEvent("PLAYER_LOGOUT")
    supercast:SetScript("OnEvent", function()
      -- Handle shutdown to prevent crash 132
      if event == "PLAYER_LOGOUT" then
        this:UnregisterAllEvents()
        this:SetScript("OnEvent", nil)
        return
      end

      if event == "PLAYER_ENTERING_WORLD" then
        -- Cache player GUID – use GetUnitGUID (SuperWoW) or fallback to UnitGUID (native)
        local getGuidFunc = GetUnitGUID or UnitGUID
        if getGuidFunc then
          playerGuid = getGuidFunc("player")
        end
        return
      end

      local guid = arg1
      local isPlayer = guid == playerGuid

      -- For non-player units: disable combat parsing events (one-time init)
      if not isPlayer and not supercast.init then
        -- disable combat parsing events in superwow mode (for non-player units)
        libcast:UnregisterEvent("CHAT_MSG_SPELL_SELF_DAMAGE")
        libcast:UnregisterEvent("CHAT_MSG_SPELL_HOSTILEPLAYER_DAMAGE")
        libcast:UnregisterEvent("CHAT_MSG_SPELL_HOSTILEPLAYER_BUFF")
        libcast:UnregisterEvent("CHAT_MSG_SPELL_FRIENDLYPLAYER_DAMAGE")
        libcast:UnregisterEvent("CHAT_MSG_SPELL_FRIENDLYPLAYER_BUFF")
        libcast:UnregisterEvent("CHAT_MSG_SPELL_PERIODIC_HOSTILEPLAYER_BUFFS")
        libcast:UnregisterEvent("CHAT_MSG_SPELL_PERIODIC_FRIENDLYPLAYER_BUFFS")
        libcast:UnregisterEvent("CHAT_MSG_SPELL_PERIODIC_HOSTILEPLAYER_DAMAGE")
        libcast:UnregisterEvent("CHAT_MSG_SPELL_PERIODIC_FRIENDLYPLAYER_DAMAGE")
        libcast:UnregisterEvent("CHAT_MSG_SPELL_PERIODIC_SELF_DAMAGE")
        libcast:UnregisterEvent("CHAT_MSG_SPELL_PARTY_DAMAGE")
        libcast:UnregisterEvent("CHAT_MSG_SPELL_PARTY_BUFF")
        libcast:UnregisterEvent("CHAT_MSG_SPELL_PERIODIC_PARTY_DAMAGE")
        libcast:UnregisterEvent("CHAT_MSG_SPELL_PERIODIC_PARTY_BUFFS")
        libcast:UnregisterEvent("CHAT_MSG_SPELL_PERIODIC_CREATURE_DAMAGE")
        libcast:UnregisterEvent("CHAT_MSG_SPELL_PERIODIC_CREATURE_BUFFS")
        libcast:UnregisterEvent("CHAT_MSG_SPELL_CREATURE_VS_CREATURE_DAMAGE")
        libcast:UnregisterEvent("CHAT_MSG_SPELL_CREATURE_VS_CREATURE_BUFF")
        supercast.init = true
      end

      if arg3 == "START" or arg3 == "CAST" or arg3 == "CHANNEL" then
        local target = arg2
        local event_type = arg3
        local spell_id = arg4
        local timer = arg5

        -- get spell info from spell id
        local spell, icon, _
        if GetSpellRec then
          local rec = GetSpellRec(spell_id)
          if rec then
            spell = rec.name
            local iconID = rec.spellIconID
            icon = iconID and GetSpellIconTexture(iconID) or nil
          end
        elseif SpellInfo and SpellInfo(spell_id) then
          spell, _, icon = SpellInfo(spell_id)
        end

        -- set fallback values
        spell = spell or UNKNOWN
        icon = icon or "Interface\\Icons\\INV_Misc_QuestionMark"

        -- skip on buff procs during cast
        if event_type == "CAST" then
          if not libcast.db[guid] or libcast.db[guid].cast ~= spell then
            -- ignore casts without 'START' event, while there is already another cast.
            -- those events can be for example a frost shield proc while casting frostbolt.
            -- we want to keep the cast itself, so we simply skip those.
            return
          end
        end

        -- For player: store in libcast.db[playerName] so pushback tracking works
        -- For others: store by GUID
        local dbKey = isPlayer and UnitName("player") or guid

        -- add cast action to the database
        if not libcast.db[dbKey] then libcast.db[dbKey] = {} end
        libcast.db[dbKey].cast = spell
        libcast.db[dbKey].rank = nil
        libcast.db[dbKey].start = GetTime()
        libcast.db[dbKey].casttime = timer or 0
        libcast.db[dbKey].icon = icon
        libcast.db[dbKey].channel = event_type == "CHANNEL" or false
      elseif arg3 == "FAIL" then
        -- For player: use playerName, for others: use GUID
        local dbKey = isPlayer and UnitName("player") or guid

        -- delete all cast entries
        if libcast.db[dbKey] then
          libcast.db[dbKey].cast = nil
          libcast.db[dbKey].rank = nil
          libcast.db[dbKey].start = nil
          libcast.db[dbKey].casttime = nil
          libcast.db[dbKey].icon = nil
          libcast.db[dbKey].channel = nil
        end
      end
    end)
  end -- if SUPERWOW_VERSION
end)