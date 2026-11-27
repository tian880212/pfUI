-- ClassicAPI integration module
-- https://github.com/brues-code/ClassicAPI
--
-- ClassicAPI 把现代（3.3.5+ / Classic Era）的 API、事件与 Lua 5.1 兼容回移植进
-- 1.12 客户端。pfUI 只在 vanilla（1.12）下才会加载本模块；TBC/WotLK 客户端本身
-- 就是现代 API，无需此 DLL。
--
-- 本模块的职责（与 chat.lua 的私有 capi 接入互补、互不覆盖）：
--   1. 统一的能力探测：ClassicAPI 是否存在、各命名空间/函数是否可用；
--   2. 把能力封装进 pfUI.api.*，供其它模块按统一接口调用（缺失时安全降级）；
--   3. 暴露 pfUI.classicapi 能力命名空间供读取原始状态。
-- 注意：/pfcapi 诊断命令由 chat.lua 独占注册，本模块不重复注册（避免后加载覆盖）。
--
-- 全部可选：DLL 不在时本模块照常注册、各 pfUI.api.* 封装返回 nil/false，
-- 调用方退回原有逻辑，绝不影响无 DLL 环境。

pfUI:RegisterModule("classicapi", "vanilla", function ()
  -- 只在 ClassicAPI 存在时才做后续封装；不存在则静默返回（HasClassicAPI 已在 api.lua 定义）。
  if not pfUI.api.HasClassicAPI() then return end

  --================= 能力探测 =================--
  -- C_PlayerCache：服务器告知过客户端的「名字 → 职业/种族」缓存。
  -- 优先取裸全局（新版 DLL），旧版把命名空间挂在 ClassicAPI 表下面。
  local C_PlayerCache = _G.C_PlayerCache
  if type(C_PlayerCache) ~= "table" and type(_G.ClassicAPI) == "table" then
    C_PlayerCache = _G.ClassicAPI.C_PlayerCache
  end
  if type(C_PlayerCache) ~= "table" then C_PlayerCache = nil end

  local C_FriendList = _G.C_FriendList
  if type(C_FriendList) ~= "table" and type(_G.ClassicAPI) == "table" then
    C_FriendList = _G.ClassicAPI.C_FriendList
  end
  if type(C_FriendList) ~= "table" then C_FriendList = nil end

  local GetPlayerInfoByGUID = _G.GetPlayerInfoByGUID
  if type(GetPlayerInfoByGUID) ~= "function" then GetPlayerInfoByGUID = nil end

  local GetCurrentChatGUID = _G.GetCurrentChatGUID
  if type(GetCurrentChatGUID) ~= "function" then GetCurrentChatGUID = nil end

  local C_UnitAuras = _G.C_UnitAuras
  if type(C_UnitAuras) ~= "table" and type(_G.ClassicAPI) == "table" then
    C_UnitAuras = _G.ClassicAPI.C_UnitAuras
  end
  if type(C_UnitAuras) ~= "table" then C_UnitAuras = nil end

  local C_ClassColor = _G.C_ClassColor
  if type(C_ClassColor) ~= "table" and type(_G.ClassicAPI) == "table" then
    C_ClassColor = _G.ClassicAPI.C_ClassColor
  end
  if type(C_ClassColor) ~= "table" then C_ClassColor = nil end

  --================= pfUI.api 统一封装 =================--
  -- 每个封装都做了「参数合法 + 能力存在」双重校验，DLL 缺失/版本旧时安全返回 nil。

  -- 名字 → 本地职业, englishClass, 本地种族, englishRace, sex, name, realm, guid。
  -- 支持「Name-Realm」完整名；查不到返回 nil。
  -- 名字必须是 2 字符以上的字符串，绝不把非法参数塞给 C 侧。
  function pfUI.api.GetPlayerInfoByName(name)
    if not C_PlayerCache or type(name) ~= "string" or string.len(name) < 2 then
      return nil
    end
    local ok, lc, ec, lr, er, sex, cname, realm, guid = pcall(
      C_PlayerCache.GetPlayerInfoByName, name)
    if not ok or not ec then return nil end
    return lc, ec, lr, er, sex, cname, realm, guid
  end

  -- GUID → englishClass, localizedRace。比从「|Hplayer:」链接反推可靠。
  function pfUI.api.GetPlayerInfoByGUID(guid)
    if not GetPlayerInfoByGUID or type(guid) ~= "string" or guid == "" then
      return nil, nil
    end
    local ok, lc, ec, lr, er = pcall(GetPlayerInfoByGUID, guid)
    if not ok or not ec then return nil, nil end
    return ec, lr
  end

  -- 静默 /who：用 C_FriendList.SendWhoQueryByName 发查询，自带服务器同款 5 秒冷却，
  -- 且完全不产生聊天输出（没有逐行结果、没有「共计N个玩家」）。失败返 false。
  function pfUI.api.SendWhoQueryByName(name)
    if not C_FriendList or not C_FriendList.SendWhoQueryByName then return false end
    if type(name) ~= "string" or name == "" then return false end
    local ok, sent = pcall(C_FriendList.SendWhoQueryByName, name)
    if not ok then return false end
    return sent and true or false
  end

  -- 持久名字缓存：跨登录保留（opt-in）。开关状态由 DLL 自己存，pfUI 不另存。
  function pfUI.api.SetPlayerCacheEnabled(enabled)
    if not C_PlayerCache or type(C_PlayerCache.SetEnabled) ~= "function" then
      return false
    end
    local ok = pcall(C_PlayerCache.SetEnabled, enabled and true or false)
    return ok
  end

  function pfUI.api.IsPlayerCacheEnabled()
    if not C_PlayerCache or type(C_PlayerCache.IsEnabled) ~= "function" then
      return nil
    end
    local ok, val = pcall(C_PlayerCache.IsEnabled)
    if not ok then return nil end
    return val
  end

  -- 光环数据：C_UnitAuras.GetAuraDataByIndex(unit, index [, filter])。
  -- 返回 AuraData 表（spellId/name/icon/applications/dispelName/expirationTime/
  -- isHelpful/isHarmful/duration/sourceGUID/...），index 从 1 起、自动跳过空槽。
  -- 这是 vanilla 下唯一能稳定拿到 aura spellId 的路（1.12 原生 UnitBuff 只有
  -- texture+count，无 spellId，白名单过滤因此失效）。缺失时安全返回 nil。
  function pfUI.api.GetAuraDataByIndex(unit, index, filter)
    if not C_UnitAuras or not C_UnitAuras.GetAuraDataByIndex then return nil end
    if type(unit) ~= "string" or unit == "" or type(index) ~= "number" or index < 1 then
      return nil
    end
    local ok, data = pcall(C_UnitAuras.GetAuraDataByIndex, unit, index, filter)
    if not ok or type(data) ~= "table" then return nil end
    return data
  end

  -- 按 spellId 直查某个单位的光环（同时搜 buff 和 debuff），返回 AuraData 表，
  -- 查不到返回 nil。比「按 index 遍历 + 图标匹配」更稳，也不受 C_UnitAuras
  -- index 与原生槽位不对齐的影响（spellId 是唯一的，index 不是）。
  function pfUI.api.GetUnitAuraBySpellID(unit, spellId)
    if not C_UnitAuras or not C_UnitAuras.GetUnitAuraBySpellID then return nil end
    if type(unit) ~= "string" or unit == "" or type(spellId) ~= "number" or spellId < 1 then
      return nil
    end
    local ok, data = pcall(C_UnitAuras.GetUnitAuraBySpellID, unit, spellId)
    if not ok or type(data) ~= "table" then return nil end
    return data
  end

  -- 一次性取一个单位全部光环（默认 buff+debuff），返回 AuraData 数组（1 起）。
  -- 传 filter（"HELPFUL"/"HARMFUL"）可限定只取增益/减益。maxCount 上限保护调用成本。
  -- 无 C_UnitAuras.GetUnitAuras 时安全返回 nil。
  function pfUI.api.GetUnitAuras(unit, filter, maxCount)
    if not C_UnitAuras or not C_UnitAuras.GetUnitAuras then return nil end
    if type(unit) ~= "string" or unit == "" then return nil end
    if maxCount == nil then maxCount = 64 end
    local ok, data = pcall(C_UnitAuras.GetUnitAuras, unit, filter, maxCount)
    if not ok or type(data) ~= "table" then return nil end
    return data
  end

  -- 槽位枚举：C_UnitAuras.GetAuraSlots(unit [, filter [, maxSlots [, continuationToken]]])。
  -- ⛔ 权威签名（作者 API 文档 + 实测 v1.23.2 双重确认）：
  --    返回 `continuationToken, slot1, slot2, ...`。第一个是续传令牌（批次未到末尾时非 nil，
  --    到末尾为 nil），后面才是 opaque 槽位号，交给 GetAuraDataBySlot/UnitAuraBySlot 读。
  --    之前误判「r1=nil r2=2 是数量」是错的：r2=2 其实是「第一个槽位号」。
  -- 这里只用 fill 形式（ClassicAPI 扩展）：把槽位号写进传入数组 slots[1..n]，
  -- DLL 同时返回 (continuationToken, n)。maxSlots 传 nil 表示一次拿全部。
  -- 返回槽位数量 n（0 表示无）；能力缺失/参数非法/调用失败返回 nil。
  function pfUI.api.GetAuraSlots(unit, filter, maxSlots, slots)
    if not C_UnitAuras or not C_UnitAuras.GetAuraSlots then return nil end
    if type(unit) ~= "string" or unit == "" then return nil end
    if type(slots) ~= "table" then slots = {} end
    local ok, token, n = pcall(C_UnitAuras.GetAuraSlots, unit, filter, maxSlots, nil, slots)
    if not ok or type(n) ~= "number" then return nil end
    return n, slots
  end

  -- 按槽位读光环（返回带字段的 AuraData 表）：C_UnitAuras.GetAuraDataBySlot(unit, slot)。
  -- ⛔ 与 UnitAuraBySlot 的 15 位置值不同，这个返回 AuraData 表（.name/.spellId/.icon/
  --    .applications/.expirationTime/.dispelName/...），字段齐全、不用数位置。
  --    槽位号必须来自 GetAuraSlots（opaque，跨帧失效）。空槽/越界返回 nil。
  function pfUI.api.GetAuraDataBySlot(unit, slot)
    if not C_UnitAuras or not C_UnitAuras.GetAuraDataBySlot then return nil end
    if type(unit) ~= "string" or unit == "" or type(slot) ~= "number" or slot < 1 then
      return nil
    end
    local ok, data = pcall(C_UnitAuras.GetAuraDataBySlot, unit, slot)
    if not ok or type(data) ~= "table" then return nil end
    return data
  end

  -- 按槽位读光环的 15 位置值：C_UnitAuras.UnitAuraBySlot(unit, slot)。
  -- ⛔ 权威 15 值顺序（与 C_UnitAuras.UnitAura 一致）：
  --    name, icon, count, dispelType, duration, expirationTime, source, isStealable,
  --    nameplateShowPersonal, spellId, canApplyAura, isBossDebuff, castByPlayer,
  --    nameplateShowAll, timeMod
  --    （spellId 在第 10 位）。空槽/越界返回 nil。能力缺失时安全返回 nil。
  function pfUI.api.UnitAuraBySlot(unit, slot)
    if not C_UnitAuras or not C_UnitAuras.UnitAuraBySlot then return nil end
    if type(unit) ~= "string" or unit == "" or type(slot) ~= "number" or slot < 1 then
      return nil
    end
    local ok, a1, a2, a3, a4, a5, a6, a7, a8, a9, a10, a11, a12, a13, a14, a15 =
      pcall(C_UnitAuras.UnitAuraBySlot, unit, slot)
    if not ok or a1 == nil then return nil end
    return a1, a2, a3, a4, a5, a6, a7, a8, a9, a10, a11, a12, a13, a14, a15
  end

  -- debuff 类型取色：C_UnitAuras.GetAuraDispelTypeColor(dispelName)。
  -- ⛔ 实测(v1.23.2)：返回一个颜色 table（{r,g,b,a}，带 GetRGB 方法），不是 r,g,b 三个值。
  --    这里统一抽成 r,g,b 三个 0~1 浮点返回，供 unitframes.lua 替代 DebuffTypeColor[dtype] 查表。
  --    dispelName 用标准值 "Magic"/"Curse"/"Disease"/"Poison"；非法名返回 nil。
  function pfUI.api.GetAuraDispelTypeColor(dispelName)
    if not C_UnitAuras or not C_UnitAuras.GetAuraDispelTypeColor then return nil end
    if type(dispelName) ~= "string" or dispelName == "" then return nil end
    local ok, color = pcall(C_UnitAuras.GetAuraDispelTypeColor, dispelName)
    if not ok or type(color) ~= "table" then return nil end
    local r, g, b = color.r, color.g, color.b
    -- 有的版本只有 GetRGB 方法、没有 r/g/b 字段。
    if (type(r) ~= "number" or type(g) ~= "number" or type(b) ~= "number")
      and type(color.GetRGB) == "function" then
      local ok2, rr, gg, bb = pcall(color.GetRGB, color)
      if ok2 and type(rr) == "number" then r, g, b = rr, gg, bb end
    end
    if type(r) ~= "number" or type(g) ~= "number" or type(b) ~= "number" then
      return nil
    end
    return r, g, b
  end

  -- 职业颜色：className 用 UnitClass 第二返回值（大写英文文件名，如 "WARRIOR"），
  -- 返回 r, g, b（0~1 浮点）。非法/未知职业返回 nil。这是全界面统一使用的同一条色，
  -- 用它替代 pfUI 本地枚举能保证聊天/框体/血条与客户端其余部分同色。
  function pfUI.api.GetClassColor(classFile)
    if not C_ClassColor or not C_ClassColor.GetClassColor then return nil end
    if type(classFile) ~= "string" or classFile == "" then return nil end
    local ok, color = pcall(C_ClassColor.GetClassColor, classFile)
    if not ok or type(color) ~= "table" then return nil end
    if type(color.r) ~= "number" or type(color.g) ~= "number" or type(color.b) ~= "number" then
      return nil
    end
    return color.r, color.g, color.b
  end

  --================= pfUI.classicapi 能力命名空间 =================--
  -- 供其它模块读取原始能力状态（chat.lua 的 /pfcapi 诊断命令也用这套判据）。
  -- 注意：/pfcapi 斜杠命令由 chat.lua 独占注册，本模块不重复注册，避免后加载覆盖。
  pfUI.classicapi = {
    hasAPI    = true,
    cache     = C_PlayerCache,         -- C_PlayerCache 表（可能 nil）
    friendList = C_FriendList,         -- C_FriendList 表（可能 nil）
    byGUID    = GetPlayerInfoByGUID,   -- 函数（可能 nil）
    chatGUID  = GetCurrentChatGUID,    -- 函数（可能 nil）
    auras     = C_UnitAuras,           -- C_UnitAuras 表（可能 nil）
    classColor = C_ClassColor,         -- C_ClassColor 表（可能 nil）
    unitEvents = pfUI.api.HasClassicUnitEvents(),  -- frame:RegisterUnitEvent 是否可用
  }
end)
