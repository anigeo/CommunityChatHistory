local _, ns = ...
local incoming = "CHAT_MSG_BN_WHISPER"
local outgoing = "CHAT_MSG_BN_WHISPER_INFORM"
local maxLines, maxAge = 128, 86400
local hooked, previous = {}, {}

function ns.WhispersEnabled()
    return CommunityChatHistoryDB.saveWhispers == true
end

function ns.SetWhispersEnabled(enabled)
    CommunityChatHistoryDB.saveWhispers = enabled
    if not enabled then
        CommunityChatHistoryDB.whispers = nil
        previous = {}
    end
end

local function readable(value)
    return canaccessvalue(value) and type(value) == "string" and value ~= ""
end

local function persistentText(value)
    return readable(value) and not value:find("|K", 1, true)
end

local function capture(frame, _, _, _, _, _, _, _, event, args)
    if event ~= incoming and event ~= outgoing then return end
    if not ns.WhispersEnabled() or not canaccessvalue(args) or type(args) ~= "table" then return end
    if frame.isTemporary and frame.chatType ~= "BN_WHISPER" then return end
    local body, id = args[1], args[13]
    if not persistentText(body) or not canaccessvalue(id) or type(id) ~= "number" then return end

    -- Account IDs and formatted player links are session-local. Store the
    -- BattleTag as the friend key and the original readable message body.
    local account = C_BattleNet.GetAccountInfoByID(id)
    if not account or not persistentText(account.battleTag) then return end
    local lines = CommunityChatHistoryDB.whispers or {}
    CommunityChatHistoryDB.whispers = lines
    local tab
    if not frame.isTemporary then tab = frame:GetID() end
    lines[#lines + 1] = {at = time(), tag = account.battleTag, tab = tab,
        text = body, sent = event == outgoing}
    if #lines > maxLines then table.remove(lines, 1) end
end

local function restore(frame, tag)
    for _, line in ipairs(previous) do
        local matches = frame.isTemporary and line.tab == nil and line.tag == tag
            or not frame.isTemporary and line.tab == frame:GetID()
        if matches and line.at >= time() - maxAge then
            local color = ChatTypeInfo[line.sent and "BN_WHISPER_INFORM" or "BN_WHISPER"]
            local name = line.tag:match("^[^#]+") or line.tag
            local direction = line.sent and "To" or "From"
            frame:AddMessage(("[%s] %s [%s]: %s"):format(date("%Y-%m-%d %H:%M", line.at),
                direction, name, line.text), color.r, color.g, color.b)
        end
    end
end

local function watch(frame)
    if not hooked[frame] then
        hooksecurefunc(frame, "AddMessage", capture)
        hooked[frame] = true
    end
end

-- A dedicated window's target can be a current-session name token. Match
-- it against the current roster only; never persist the token or real name.
local function friendTag(target)
    if not readable(target) then return end
    local match
    for index = 1, BNGetNumFriends() do
        local info = C_BattleNet.GetFriendAccountInfo(index)
        if info and persistentText(info.battleTag) then
            if target == info.battleTag or (readable(info.accountName) and target == info.accountName) then
                if match and match ~= info.battleTag then return end
                match = info.battleTag
            end
        end
    end
    return match
end

local events = CreateFrame("Frame")
events:RegisterEvent("PLAYER_LOGIN")
events:SetScript("OnEvent", function()
    if ns.WhispersEnabled() then
        local cutoff = time() - maxAge
        for _, line in ipairs(CommunityChatHistoryDB.whispers or {}) do
            if line.at >= cutoff then previous[#previous + 1] = line end
        end
        CommunityChatHistoryDB.whispers = {unpack(previous)}
    end
    for _, name in ipairs(CHAT_FRAMES) do
        local frame = _G[name]
        if frame then
            watch(frame)
            if not frame.isTemporary then restore(frame) end
        end
    end
    hooksecurefunc("FCF_OpenTemporaryWindow", function(kind, target)
        if kind ~= "BN_WHISPER" or not readable(target) then return end
        for _, name in ipairs(CHAT_FRAMES) do
            local frame = _G[name]
            if frame and frame.inUse and frame.isTemporary and frame.chatType == kind
                and readable(frame.chatTarget) and frame.chatTarget == target then
                watch(frame)
                if ns.WhispersEnabled() and #previous > 0 then
                    restore(frame, friendTag(target))
                end
            end
        end
    end)
end)
