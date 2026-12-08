local addon, ns = ...
local previous = {}
local restored = {}
local maxLines = 128

local function displayableText(value)
    return canaccessvalue(value) and type(value) == "string"
        and value ~= ""
end

local function readableText(value)
    return displayableText(value) and not value:find("|K", 1, true)
end

local function channelKey(name)
    if readableText(name) then
        return name:lower():match("(community:%d+:%d+)")
    end
end

local hooked = {}
local lastResult = "waiting for a Community message"
local destinations = {}

local function destination(frame, text, args)
    if canaccessvalue(args) and type(args) == "table" then
        local key = channelKey(args[9]) or channelKey(args[4])
        if key then
            return key
        end
    end
    local key = channelKey(text:match("|Hchannel:([^|]+)"))
    if key then
        return key
    end
    local number = text:match("|Hchannel:channel:(%d+)")
    if number then
        local _, name = GetChannelName(tonumber(number))
        key = channelKey(name)
        if key then
            return key
        end
    end
    -- A tab subscribed to just one Community identifies it unambiguously.
    local channels = {GetChatWindowChannels(frame:GetID())}
    for i = 1, #channels, 2 do
        local candidate = channelKey(channels[i])
        if candidate and key and key ~= candidate then
            return nil
        end
        key = candidate or key
    end
    return key
end

local function formatLiveRow(frame, args)
    local buffer = frame.historyBuffer
    local entry = buffer and buffer:GetEntryAtIndex(1)
    if not entry then return end
    local key
    if canaccessvalue(args) and type(args) == "table" then
        key = channelKey(args[9]) or channelKey(args[4])
    end
    local club, stream
    if key then club, stream = key:match("community:(%d+):(%d+)") end
    local at = time()
    -- Other AddMessage hooks may still decorate this row. Use its final
    -- text and keep the original entry, sender link and clickable body.
    C_Timer.After(0, function()
        local text = entry.message
        if not displayableText(text) or not text:find("|Hchannel:", 1, true) then return end
        local lineID = tonumber(text:match("|Haddon:Everchat:line:(%d+)|h"))
        local formatted = CommunityChatHistory_FormatLine(text, at, club, stream, lineID)
        if formatted ~= text then
            entry.message = formatted
            frame:MarkDisplayDirty()
        end
    end)
end

local function capture(frame, text, _, _, _, _, _, _, event, args)
    if event ~= "CHAT_MSG_COMMUNITIES_CHANNEL" then
        return
    end
    formatLiveRow(frame, args)
    if not readableText(text) then
        lastResult = "skipped unreadable text or a session-only name token"
        return
    end
    local key = destination(frame, text, args)
    if not key then
        lastResult = "could not identify the Community channel"
        return
    end
    -- The same delivery can reach several tabs. Keep one copy per channel.
    local lineID
    if canaccessvalue(args) and type(args) == "table" then
        local id = args[11]
        if canaccessvalue(id) and type(id) == "number" and id > 0 then
            lineID = id
        end
    end
    local last = destinations[key]
    if lineID and last == lineID then
        return
    end
    destinations[key] = lineID
    local lines = CommunityChatHistoryDB
    lines[#lines + 1] = {channel = key, text = text, rendered = true, at = time()}
    if #lines > maxLines then
        table.remove(lines, 1)
    end
    lastResult = "saved a Community message"
end

local function watchFrames()
    for id = 1, Constants.ChatFrameConstants.MaxChatWindows do
        local frame = _G["ChatFrame" .. id]
        if frame and not hooked[frame] then
            hooksecurefunc(frame, "AddMessage", capture)
            hooked[frame] = true
        end
    end
end

-- All streams restored to this tab see the same pre-backfill rows. Read the
-- frame lazily, once, and narrow suffix matches before comparing whole lines.
local function visibleMatcher(frame)
    local texts, indexes = nil, {}
    return function(line, matched)
        if not texts then
            texts = {}
            for i = 1, frame:GetNumMessages() do
                local text = frame:GetMessageInfo(i)
                if displayableText(text) then texts[#texts + 1] = text end
            end
        end
        local width = math.min(8, #line.text)
        local index = indexes[width]
        if not index then
            index = {}
            indexes[width] = index
            for i, text in ipairs(texts) do
                local suffix = text:sub(-width)
                local bucket = index[suffix]
                if not bucket then
                    bucket = {}
                    index[suffix] = bucket
                end
                bucket[#bucket + 1] = i
            end
        end
        local candidates = index[line.text:sub(-width)]
        if candidates then
            for _, i in ipairs(candidates) do
                local text = texts[i]
                if not matched[i] and text:sub(-#line.text) == line.text
                    and (line.rendered or (line.sender and text:find(line.sender, 1, true))) then
                    matched[i] = true
                    return true
                end
            end
        end
    end
end

local requested = {}
local answered = {}
local imported = 0
local tabCounts = {}
local historyStatus = "waiting for a subscribed Community tab"

local focusedCommunityStreams = false
local function loadClubHistory(key)
    local club, stream = key:match("community:(%d+):(%d+)")
    club, stream = tonumber(club), tonumber(stream)
    local ranges = C_Club.GetMessageRanges(club, stream)
    local range = ranges and ranges[#ranges]
    local newest = range and range.newestMessageId
    local oldest = range and range.oldestMessageId
    if not newest or not oldest or newest.epoch < oldest.epoch
        or (newest.epoch == oldest.epoch and newest.position < oldest.position) then
        if not requested[key] or GetTime() - requested[key] >= 10 then
            requested[key] = GetTime()
            if not focusedCommunityStreams and C_Club.FocusCommunityStreams
                and C_Club.GetStreamInfo and C_Club.GetStreamInfo(club, stream) then
                C_Club.FocusCommunityStreams()
                focusedCommunityStreams = true
            end
            -- Use the same initial request as the Communities window.
            C_Club.RequestMoreMessagesBefore(club, stream, nil)
        end
        if answered[key] then
            return {}
        end
        historyStatus = "waiting for Community history"
        return
    end
    return C_Club.GetMessagesBefore(club, stream, newest, maxLines)
end

local function knownName(name)
    return displayableText(name) and name ~= UNKNOWN and name ~= UNKNOWNOBJECT
        and name ~= RETRIEVING_DATA and name ~= "Unknown"
end

local function streamName(number, label, club, stream)
    if not club and GetChannelName then
        local _, raw = GetChannelName(tonumber(number))
        local key = channelKey(raw)
        if key then
            club, stream = key:match("community:(%d+):(%d+)")
        end
    end
    local info = club and C_Club and C_Club.GetStreamInfo and C_Club.GetStreamInfo(tonumber(club), tonumber(stream))
    local name = canaccessvalue(info) and info and displayableText(info.name) and info.name
    if knownName(name) then
        return name
    end
    local full = label:gsub("^%d+%.%s*", "")
    local short = full:match("^.- %- (.+)$") or full
    if knownName(short) and not channelKey(short) then
        return short
    end
end

-- Share the channel label and timestamp format between live and restored rows.
function CommunityChatHistory_FormatLine(text, epoch, club, stream, lineID)
    local stamp = date("[%Y-%m-%d %H:%M]", epoch)
    if lineID then
        stamp = ("|Haddon:Everchat:line:%d|h%s|h"):format(lineID, stamp)
    end
    stamp = stamp .. " "
    if not displayableText(text) then
        return stamp .. text
    end
    local first, last, link, number, label = text:find("(|Hchannel:[^|]+|h)%[(%d+)%.%s*([^%]]+)%]|h")
    if not first then
        first, last, link, number, label = text:find("(|Hchannel:channel:(%d+)|h)%[([^%]]+)%]|h")
    end
    if not first then
        return stamp .. text
    end

    local name = streamName(number, label, club, stream)
    if not name then
        return stamp .. text:sub(first)
    end
    -- Blizzard puts its own timestamp before the channel link. Replace that
    -- prefix while retaining the sender link and the message body verbatim.
    return stamp .. ("%s[%s. %s]|h"):format(link, number, name) .. text:sub(last + 1)
end

-- Rebuild the normal chat-tab links from this historical message's IDs.
-- Dispatching a synthetic live event would use the last live sender instead.
local function channelStyle(key)
    local club, stream = key:match("community:(%d+):(%d+)")
    club, stream = tonumber(club), tonumber(stream)
    local raw = ("Community:%s:%s"):format(club, stream)
    local number = GetChannelName and GetChannelName(raw)
    local style = {club = club, stream = stream, prefix = ""}
    local util = ChatFrameUtil
    if GetChannelName and (not number or number == 0) then
        style.waitingForName = true
        return style
    end
    if number and number > 0 then
        local label = number .. ". " .. raw
        if util and util.ResolvePrefixedChannelName then
            label = util.ResolvePrefixedChannelName(label) or label
        end
        if not streamName(number, label, club, stream) then
            style.waitingForName = true
            return style
        end
        style.prefix = ("|Hchannel:channel:%d|h[%s]|h "):format(number, label)
    end
    local info = ChatTypeInfo and (ChatTypeInfo["CHANNEL" .. tostring(number)] or ChatTypeInfo.COMMUNITIES_CHANNEL)
    if util and util.GetCommunitiesChannelColor then
        style.r, style.g, style.b = util.GetCommunitiesChannelColor(club, stream)
    end
    if info and not style.r then
        style.r, style.g, style.b = info.r, info.g, info.b
    end
    style.colorID = info and info.id
    style.senderFormat = util and util.GetOutMessageFormatKey and util.GetOutMessageFormatKey("COMMUNITIES_CHANNEL") or "%s: "
    return style
end

local function formatCommunityLine(style, message, sender)
    local id = message.messageId
    local epoch = math.floor(id.epoch / 1000000)
    local by = ""
    if sender then
        local label = "[" .. sender .. "]"
        local account = message.author.bnetAccountId
        if canaccessvalue(account) and account and account ~= 0 and GetBNPlayerCommunityLink then
            label = GetBNPlayerCommunityLink(sender, label, account, style.club, style.stream, id.epoch, id.position)
        elseif readableText(sender) and GetPlayerCommunityLink then
            label = GetPlayerCommunityLink(sender, label, style.club, style.stream, id.epoch, id.position)
        end
        by = style.senderFormat:format(label)
    end
    local lookup = CommunityChatLinks_RestoredBody or ForeverCommunityLinks_HistoryBody
    local saved = lookup and lookup(style.club, style.stream, message)
    local body = saved or message.content
    if ForeverCommunityLinks_DecodeMessage then
        body = ForeverCommunityLinks_DecodeMessage(body)
    end
    return CommunityChatHistory_FormatLine(style.prefix .. by .. body, epoch, style.club, style.stream)
end

local function collectLines(isVisible, messages, seen, channel, pending)
    local style = channelStyle(channel)
    if style.waitingForName then
        return 0, 0, true
    end
    local matched = {}
    local restricted, empty = 0, 0
    for _, message in ipairs(messages) do
        if not canaccessvalue(message) or not canaccessvalue(message.destroyed) then
            restricted = restricted + 1
        elseif not message.destroyed then
            if displayableText(message.content) then
                local id = message.messageId
                local key = id.epoch .. ":" .. id.position
                if not seen[key] then
                    local author = canaccessvalue(message.author) and message.author
                    local sender = author and displayableText(author.name) and author.name
                    local line = {text = message.content, sender = sender}
                    if not isVisible(line, matched) then
                        pending[#pending + 1] = {
                            text = formatCommunityLine(style, message, sender), style = style,
                            epoch = id.epoch, position = id.position, channel = channel,
                        }
                    end
                    seen[key] = true
                end
            elseif canaccessvalue(message.content) then
                empty = empty + 1
            else
                restricted = restricted + 1
            end
        end
    end
    return restricted, empty
end

local function earlier(a, b)
    if a.epoch ~= b.epoch then
        return a.epoch < b.epoch
    end
    if a.channel ~= b.channel then
        return a.channel < b.channel
    end
    return a.position < b.position
end

-- The normal chat slots extend through the message formatter. Our extra
-- slot identifies just the rows inserted by this instance of the addon.
local replayRows = setmetatable({}, {__mode = "k"})
local function replayRow(_, _, _, _, _, _, _, _, _, _, tag)
    if canaccessvalue(tag) and type(tag) == "table" then
        return replayRows[tag]
    end
end

-- A cache reply can arrive after initial backfill. Update only rows we
-- inserted, retaining their tag, timestamp, tab and original position.
function CommunityChatHistory_UpdateLinkedRow(club, stream, message)
    local key = "community:" .. club .. ":" .. stream
    for _, line in pairs(replayRows) do
        if line.channel == key and line.epoch == message.messageId.epoch and line.position == message.messageId.position then
            local frame = line.frame
            if frame and frame.historyBuffer and frame.UnpackageEntry then
                for _, entry in frame.historyBuffer:EnumerateIndexedEntries() do
                    if replayRow(frame:UnpackageEntry(entry)) == line then
                        local author = message.author
                        local sender = canaccessvalue(author) and author and displayableText(author.name) and author.name
                        line.text = formatCommunityLine(line.style, message, sender)
                        entry.message = line.text
                        frame:MarkDisplayDirty()
                        break
                    end
                end
            end
        end
    end
end

local function insertHistory(frame, pending)
    if #pending == 0 then
        return 0
    end
    if not frame.BackFillMessage then
        table.sort(pending, earlier)
        for _, line in ipairs(pending) do
            local style = line.style
            frame:AddMessage(line.text, style.r, style.g, style.b, style.colorID)
        end
        return #pending
    end

    -- A second stream (or a previously restricted line) can arrive later.
    -- Merge with our rows still on screen; leave live rows and their metadata intact.
    local existing = {}
    for i = 1, frame:GetNumMessages() do
        local line = replayRow(frame:GetMessageInfo(i))
        if line then
            pending[#pending + 1] = line
            existing[line] = true
        end
    end
    if next(existing) then
        frame:RemoveMessagesByPredicate(replayRow)
    end
    table.sort(pending, earlier)
    local room = frame.GetMaxLines and (frame:GetMaxLines() - frame:GetNumMessages()) or #pending
    local added = 0
    for i = #pending, math.max(1, #pending - room + 1), - 1 do
        local line = pending[i]
        local style = line.style
        local tag = {}
        if not existing[line] then
            added = added + 1
        end
        line.frame = frame
        replayRows[tag] = line
        frame:BackFillMessage(line.text, style.r, style.g, style.b, style.colorID, nil, nil, nil, nil, nil, tag)
    end
    return added
end

local loginReport

local function refillTab(frame, subscriptions, state, report)
    local streams = {}
    local waiting = false
    for channel in pairs(subscriptions) do
        if not (state[channel] and state[channel].complete) then
            local ok, messages = pcall(loadClubHistory, channel)
            if ok and canaccessvalue(messages) and type(messages) == "table" then
                streams[channel] = messages
                if report then
                    report[channel] = #messages .. " received"
                end
            else
                waiting = true
                if report then
                    report[channel] = ok and "waiting for messages" or "history API error"
                end
            end
        end
    end
    -- Request every subscribed stream before waiting for their replies.
    -- Backfilled rows can be merged again when another stream arrives.
    if not next(streams) or (waiting and not frame.BackFillMessage) then
        return
    end
    local pending, totalRestricted, totalEmpty = {}, 0, 0
    local waitingForName = false
    local isVisible = visibleMatcher(frame)
    for channel, messages in pairs(streams) do
        local seen = state[channel] or {}
        local restricted, empty, unnamed = collectLines(isVisible, messages, seen, channel, pending)
        totalRestricted = totalRestricted + restricted
        totalEmpty = totalEmpty + empty
        if report and unnamed then
            report[channel] = "waiting for channel label or number"
        end
        if unnamed then
            waitingForName = true
        end
        -- Keep the individual message IDs when a stream finishes. A manual
        -- refresh reopens it and uses those IDs to skip previously restored rows.
        seen.complete = #messages > 0 and not unnamed and restricted == 0
        state[channel] = seen
    end
    local added = insertHistory(frame, pending)
    tabCounts[frame:GetID()] = (tabCounts[frame:GetID()] or 0) + added
    imported = imported + added
    if report and #pending > 0 then
        report.lastInserted = added
        report.frameSize = frame:GetNumMessages()
    end
    historyStatus = waitingForName and "waiting for Community channel names"
        or ("Community history loaded (%d restricted, %d without text)"):format(totalRestricted, totalEmpty)
end

local function tabSubscriptions()
    local tabs = {}
    -- Blizzard reserves ChatFrame1 for General.
    for id = 2, Constants.ChatFrameConstants.MaxChatWindows do
        if _G["ChatFrame" .. id] and FCF_IsChatWindowIndexActive(id) then
            local subscribed = {}
            local channels = {GetChatWindowChannels(id)}
            for i = 1, #channels, 2 do
                local key = channelKey(channels[i])
                if key then
                    subscribed[key] = true
                end
            end
            tabs[id] = subscribed
        end
    end
    return tabs
end

local function restore()
    local native = C_Club and C_Club.GetMessageRanges and C_Club.GetMessagesBefore
        and C_Club.RequestMoreMessagesBefore
    local needsRetry = false
    if not native then
        historyStatus = "club history API unavailable"
    end
    for id, subscribed in pairs(tabSubscriptions()) do
        local frame = _G["ChatFrame" .. id]
        restored[id] = restored[id] or {}
        if native then
            local report
            if loginReport then
                loginReport.tabs[id] = loginReport.tabs[id] or {}
                report = loginReport.tabs[id]
                report.detected = next(subscribed) ~= nil
                report.visibleRows = frame:GetNumMessages()
            end
            if not pcall(refillTab, frame, subscribed, restored[id], report) then
                if report then
                    report.failed = true
                end
                historyStatus = "Community history could not be displayed"
            end
            for channel in pairs(subscribed) do
                local seen = restored[id][channel]
                if not seen or not seen.complete then
                    needsRetry = true
                end
            end
        else
            local pending, matched = {}, {}
            local isVisible = visibleMatcher(frame)
            for _, line in ipairs(previous) do
                if subscribed[line.channel] and not restored[id][line.channel]
                    and not isVisible(line, matched) then
                    local sender = line.sender and ("[" .. line.sender .. "] ") or ""
                    pending[#pending + 1] = CommunityChatHistory_FormatLine(sender .. line.text, line.at)
                end
            end
            for _, text in ipairs(pending) do
                frame:AddMessage(text)
            end
            tabCounts[id] = (tabCounts[id] or 0) + #pending
            imported = imported + #pending
            for key in pairs(subscribed) do
                restored[id][key] = true
            end
        end
    end
    return needsRetry
end

local enteredWorld = false
local manualRefreshUntil = 0
local retryScheduled = false
local function checkLoginHistory()
    watchFrames()
    if not CommunityChatHistoryDB
        or (CommunityChatHistoryDB.restoreEnabled == false and GetTime() >= manualRefreshUntil)
    then
        return
    end
    if restore() then
        historyStatus = "waiting for remaining Community history"
        -- Several channel events can arrive together. Only one timer needs to
        -- check again if the server finishes loading without another event.
        if not retryScheduled then
            retryScheduled = true
            C_Timer.After(30, function()
                retryScheduled = false
                checkLoginHistory()
            end)
        end
    end
end

local checkQueued = false
local function queueHistoryCheck()
    if checkQueued then return end
    checkQueued = true
    C_Timer.After(0, function()
        checkQueued = false
        checkLoginHistory()
    end)
end

local events = CreateFrame("Frame")
events:RegisterEvent("ADDON_LOADED")
events:RegisterEvent("PLAYER_ENTERING_WORLD")
events:RegisterEvent("CHANNEL_UI_UPDATE")
if C_Club and C_Club.GetMessageRanges then
    events:RegisterEvent("CLUB_MESSAGE_HISTORY_RECEIVED")
    events:RegisterEvent("INITIAL_CLUBS_LOADED")
    if C_EventUtils and C_EventUtils.IsEventValid("UPDATE_CHAT_WINDOWS") then
        events:RegisterEvent("UPDATE_CHAT_WINDOWS")
    end
    if C_EventUtils and C_EventUtils.IsEventValid("CLUB_STREAM_SUBSCRIBED") then
        events:RegisterEvent("CLUB_STREAM_SUBSCRIBED")
    end
    if C_EventUtils and C_EventUtils.IsEventValid("CLUB_STREAMS_LOADED") then
        events:RegisterEvent("CLUB_STREAMS_LOADED")
    end
end
events:SetScript("OnEvent", function(_, event, ...)
    if event == "ADDON_LOADED" then
        if ... == addon then
            CommunityChatHistoryDB = CommunityChatHistoryDB or {}
            for i, line in ipairs(CommunityChatHistoryDB) do
                previous[i] = line
            end
        end
    else
        if event == "INITIAL_CLUBS_LOADED" then
            requested, answered, focusedCommunityStreams = {}, {}, false
        end
        if event == "CLUB_MESSAGE_HISTORY_RECEIVED" then
            local club, stream = ...
            if club and stream then
                answered["community:" .. club .. ":" .. stream] = true
            end
        end
        if event == "PLAYER_ENTERING_WORLD" and not enteredWorld then
            enteredWorld = true
            local _, isReload = ...
            if not isReload and CommunityChatHistoryDB then
                loginReport = {at = time(), tabs = {}}
                CommunityChatHistoryDB.lastLogin = loginReport
            end
            -- Chat tabs, channel numbers, and downloaded ranges can become
            -- available separately, without a final ready event.
            for _, delay in ipairs({1, 3, 8, 15, 30, 60}) do
                C_Timer.After(delay, checkLoginHistory)
            end
        end
        if enteredWorld then
            queueHistoryCheck()
        end
    end
end)



function ns.Enabled()
    return CommunityChatHistoryDB.restoreEnabled ~= false
end

function ns.SetEnabled(enabled)
    manualRefreshUntil = 0
    CommunityChatHistoryDB.restoreEnabled = enabled
    if enabled then
        checkLoginHistory()
    end
end

function ns.Refresh()
    -- Allow late history replies to finish this request when automatic restore is off.
    manualRefreshUntil = GetTime() + 60
    for _, streams in pairs(restored) do
        for _, seen in pairs(streams) do
            if type(seen) == "table" then
                seen.complete = false
            end
        end
    end
    checkLoginHistory()
end

function ns.Status()
    local lines = {historyStatus}
    for id = 2, Constants.ChatFrameConstants.MaxChatWindows do
        if tabCounts[id] then
            local name = GetChatWindowInfo(id)
            lines[#lines + 1] = ("%s — %d messages restored"):format(name or ("Tab " .. id), tabCounts[id])
        end
    end
    return table.concat(lines, "\n")
end

function ns.Diagnostics()
    return ("Community Chat History %s | automatic=%s | restored=%d locally saved=%d | %s | %s"):format(
        C_AddOns.GetAddOnMetadata(addon, "Version"), tostring(ns.Enabled()), imported, #CommunityChatHistoryDB,
        ns.Status():gsub("\n", " / "), lastResult)
end
