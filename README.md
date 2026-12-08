# Community Chat History

Restore recent Blizzard Community messages to the WoW chat tabs where you read them. A tab subscribed to two community channels gets one chronological history, including messages from previous days. The default General tab is skipped. Any other active, subscribed tab can receive history.

## Get started

1. Install the addon in `World of Warcraft/_forever_/Interface/AddOns/CommunityChatHistory/`, with `CommunityChatHistory.toc` directly inside. The addon targets WoW Forever, interface 16001, and works independently.
2. Use WoW’s chat-tab settings to add the community channels you want to a separate tab. The addon follows those subscriptions automatically.
3. Open **Settings → AddOns → Community Chat History**. **Restore community history on login** is enabled by default. **History status** shows progress and per-tab restoration counts.

Restored messages include the date and channel, for example `[2026-12-02 01:44] [6. General]`. The channel number comes from the current client. A community stream named “General” can appear in your dedicated tab even though WoW’s default General **tab** is excluded.

## Battle.net friend whispers

Enable **Save Battle.net whisper history on this character** in the addon settings. Readable incoming and outgoing whispers received while playing are saved locally, up to 128 displayed lines across tabs for one day. Regular tabs, including General, replay their own whispers at login. Dedicated friend tabs replay when reopened if the current Battle.net friend list identifies the target. Turning the setting off deletes the saved whispers. Only the player who wants local history needs the addon.

## If a tab is empty after login

Blizzard can supply chat subscriptions, channel names, and message ranges at different times. A fresh login may take longer than a UI reload. Once a subscribed stream is detected, the addon continues checking for delayed data. Check **History status** or click **Refresh history** to request another pass. Refreshing preserves previously seen message IDs so the same rows are not added again.

The addon requests up to **128 recent messages per stream**. The tab’s available scrollback limits how many rows can be displayed. Per-character storage also keeps up to 128 readable community lines as a fallback when the native history API is unavailable. A local saved count of zero can coexist with a successful restore from Blizzard.

For a bug report, include whether you logged in fresh or reloaded, which tab and channels were involved, and the result of **Copy diagnostics**. Press Command+C or Ctrl+C to copy the highlighted text.

## Working on the addon

- [CommunityChatHistory.lua](CommunityChatHistory.lua) handles tab subscriptions, server requests, retry timing, formatting, and replay. Start with `loadClubHistory` for missing server data, `refillTab` for per-stream completion, or `insertHistory` for ordering and duplicates.
- [Settings.lua](Settings.lua) implements the automatic-restore checkbox, manual refresh, per-tab status, and diagnostics.
- [CommunityChatHistory.toc](CommunityChatHistory.toc) defines load order and the per-character saved variable `CommunityChatHistoryDB`. Optional Community Chat Links hooks can restore a locally saved linked draft when its server message ID matches. With Links 0.10.0 and History 1.3.0, a later peer-cache reply can also update an already restored row in place. Peers serving cached links only need Links.

Keep stream identity and full timestamps when merging late batches. Preserve live rows and their metadata during backfill. A stream’s seen-ID set must survive manual refresh. Only one delayed retry should be outstanding while the server is loading. Local capture must skip unreadable values and session-only name tokens.

### Verify a change

1. Run `luac -p CommunityChatHistory.lua` and `luac -p Settings.lua` from this folder.
2. Log in fresh with two community channels subscribed to the same non-General tab. Allow time for the second stream to arrive and verify that both histories merge by date and time. Check that General receives no replay.
3. Click **Refresh history** twice. Look for duplicate rows or reordered messages across midnight.
4. Disable automatic restoration, log in again, and check that **Refresh history** still works on demand. Re-enable the setting when finished.
