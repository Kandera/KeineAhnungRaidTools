local addonName, KART = ...
local KAUtil = LibStub("KAUtil-1.0")

-- Saves (or overwrites) a profile with the current KART_Settings and makes it the active one.
function KART.SaveProfile(name)
    -- The council switch and the sheet are raid state, like autoLogOwned is runtime state.
    -- A profile must not carry either one onto another character.
    -- breakEndsAt is the break running now (BreakTimer.lua), not a preference.
    local snapshot = KAUtil.DeepCopy(KART_Settings)
    snapshot.kartCouncilActive = nil
    snapshot.lcSheet = nil
    snapshot.breakEndsAt = nil
    KART_Profiles[name] = snapshot
    KART_Settings.activeProfile = name
end

-- Replaces KART_Settings with a deep copy of the named profile, re-merges any settings keys the
-- profile predates (KART.Defaults), marks it active, and pushes the result into every widget.
function KART.LoadProfile(name)
    local snapshot = KART_Profiles[name]
    -- Checked as a TABLE, not just for presence, and checked BEFORE the wipe below. KART_Profiles is
    -- a SavedVariable: hand-edited, half-written after a crash, or touched by another addon. A
    -- snapshot that came back as a string reached DeepCopy's pairs() and threw -- with KART_Settings
    -- already wiped, which costs the player every setting they have and leaves an error on screen
    -- rather than a profile that simply refused to load.
    if type(snapshot) ~= "table" then return end
    -- Language is only applied once at load (Core.lua) and the language picker itself reloads to
    -- switch it, so a profile that stored a different language needs the same reload to take effect.
    local prevLang = KART_Settings.language
    local prevOwned = KART_Settings.autoLogOwned -- runtime log ownership, restored below (not a preference)
    -- Raid state, not a preference. An old profile may still contain both keys.
    local prevCouncil = KART_Settings.kartCouncilActive
    local prevSheet = KART_Settings.lcSheet
    if type(prevSheet) == "table" then prevSheet = KAUtil.DeepCopy(prevSheet) end
    local prevBreakEnd = KART_Settings.breakEndsAt
    -- LibDBIcon holds a REFERENCE to the minimap sub-table it was registered with (Core.lua
    -- ADDON_LOADED) — keep that table's identity across profile loads, otherwise icon position
    -- changes are written into an orphaned table until the next reload.
    local minimapTbl = KART_Settings.minimap
    wipe(KART_Settings)
    for k, v in pairs(KAUtil.DeepCopy(snapshot)) do
        KART_Settings[k] = v
    end
    KAUtil.MergeDefaults(KART_Settings, KART.Defaults)
    if KART.CT and KART.CT.MigrateProfile then
        KART.CT.MigrateProfile(KART_Settings.ct)
    end
    if minimapTbl then
        local loaded = KART_Settings.minimap
        wipe(minimapTbl)
        if type(loaded) == "table" then
            for k, v in pairs(loaded) do minimapTbl[k] = v end
        end
        KART_Settings.minimap = minimapTbl
    end
    KART_Settings.activeProfile = name
    -- autoLogOwned is runtime state, not a preference — it only means "KART started the log that is
    -- running right now". A snapshot taken while KART was logging would otherwise restore a true
    -- claim over a log this session never started (or over no log at all), and AutoLog.Evaluate
    -- would later stop a log the player started by hand. Re-derive it from what's actually running.
    KART_Settings.autoLogOwned = prevOwned and LoggingCombat() or false
    -- Writes back the value this character already had. It does not turn the council on.
    -- The merge rule forbids a setter that changes the switch.
    KART_Settings.kartCouncilActive = prevCouncil and true or false
    if type(prevSheet) == "table" then
        KART_Settings.lcSheet = prevSheet
    else
        KART_Settings.lcSheet = nil
    end
    -- The break running now stays. An old profile's stamp would reopen a break on the next reload.
    KART_Settings.breakEndsAt = prevBreakEnd
    if KART_Settings.language ~= prevLang then
        ReloadUI() -- language change needs a reload; the reload re-runs SyncSettingsToUI on load
        return
    end
    KART.SyncSettingsToUI()
end

-- Removes a saved profile. Does not touch KART_Settings itself — deleting a profile only
-- removes the saved snapshot, never the currently-loaded values.
function KART.DeleteProfile(name)
    KART_Profiles[name] = nil
    if KART_Settings.activeProfile == name then
        KART_Settings.activeProfile = nil
    end
end

function KART.RefreshProfileButton()
    if not KART.BtnProfile then return end
    local name = KART_Settings and KART_Settings.activeProfile
    KART.BtnProfile.text:SetText(KART.L.PROFILE_LABEL_PREFIX .. (name or KART.L.PROFILE_NONE))
end

function KART.ShowSaveProfileDialog()
    KART.UI:ShowInputDialog({
        title = KART.L.PROFILE_SAVE_NEW_TEXT,
        maxLetters = 32,
        emptyMessage = KART.L.PROFILE_NAME_EMPTY,
        okLabel = KART.L.BTN_ACCEPT,
        cancelLabel = KART.L.BTN_CANCEL,
        onAccept = function(name)
            if KART_Profiles[name] then
                local dlg = StaticPopupDialogs["KART_PROFILE_OVERWRITE_CONFIRM"]
                dlg.text = KART.L.PROFILE_OVERWRITE_CONFIRM_TEXT
                dlg.button1, dlg.button2 = KART.L.BTN_ACCEPT, KART.L.BTN_CANCEL
                StaticPopup_Show("KART_PROFILE_OVERWRITE_CONFIRM", name, nil, { name = name })
            else
                KART.SaveProfile(name)
                KART.RefreshProfileButton()
            end
        end,
    })
end

KART.UI:RegisterStaticPopup("KART_PROFILE_OVERWRITE_CONFIRM", {
    text = "A profile named '%s' already exists. Overwrite it?", -- overwritten with KART.L.PROFILE_OVERWRITE_CONFIRM_TEXT before every StaticPopup_Show call
    button1 = ACCEPT,
    button2 = CANCEL,
    OnAccept = function(self, data)
        KART.SaveProfile(data.name)
        KART.RefreshProfileButton()
    end,
})

KART.UI:RegisterStaticPopup("KART_PROFILE_DELETE_CONFIRM", {
    text = "Really delete profile '%s'?", -- overwritten with KART.L.PROFILE_DELETE_CONFIRM_TEXT before every StaticPopup_Show call
    button1 = YES,
    button2 = NO,
    OnAccept = function(self, data)
        KART.DeleteProfile(data.name)
        KART.RefreshProfileButton()
    end,
})
