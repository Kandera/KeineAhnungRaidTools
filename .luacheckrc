-- WoW runs Lua 5.1. Every WoW API the addon touches is declared read-only here; the addon's
-- own SavedVariables are declared writable. Anything not listed is reported as an undefined
-- global, which is what catches a typo in a global name.
std = "lua51"
max_line_length = false
-- 25 is the ceiling for a new function. The 21 functions already over it carry
-- `-- luacheck: ignore 561` on their own line. Do not exempt a whole file.
max_cyclomatic_complexity = 25
-- vendored verbatim, not ours to lint. .lua/ and .luarocks/ are the check
-- workflow's toolchain, installed into the workspace; linting them lints LuaJIT
-- and luacheck themselves.
exclude_files = { "Libs/LibStub/", "Libs/CallbackHandler-1.0/", "Libs/AceComm-3.0/", "archive/", ".lua/", ".luarocks/" }

-- WoW hands every event/callback a fixed signature; addon code routinely ignores arguments
-- it doesn't need (e.g. `event` in an OnEvent handler). That is normal WoW addon style, not
-- a defect, so this category is disabled globally rather than annotated at each call site.
unused_args = false

-- Two blanket suppressions on the unchanged tree, both config-level so no addon file is touched:
--   211/addonName: every addon file destructures WoW's file-load vararg as (addonName, KART);
--     files that only need the table leave addonName unused by the load convention itself.
--   611, 612: pre-existing trailing/blank-line whitespace noise in a few files, orthogonal to
--     correctness -- fixing it would mean editing addon .lua files, which this task must not do.
ignore = { "211/addonName", "611", "612" }

-- The harness deliberately installs globals: run.lua exports the assertion helpers as T and
-- wow_stubs.lua exports the roster controls as KARTTEST, so every test file can use them
-- without a require. Declared here rather than excluding tests/ from linting altogether.
files["tests/"] = {
    -- Long linear cases are normal in a test file. The ceiling applies to addon code.
    max_cyclomatic_complexity = false,
    globals = { "T", "KARTTEST", "NSAPI", "UIParent", "C_ChatInfo", "C_PartyInfo", "C_Item", "strmatch",
                "wipe", "UnitExists", "UnitName", "UnitGUID", "UnitIsPlayer", "UnitOwnerGUID",
                "UnitIsGroupLeader",
                "UnitIsGroupAssistant", "IsInRaid", "IsInGroup", "GetNumGroupMembers",
                "Ambiguate", "GetRealmName", "GetNormalizedRealmName", "GetTime",
                "GetInventoryItemLink", "GetInventoryItemDurability", "GetWeaponEnchantInfo", "GetAverageItemLevel",
                "INVSLOT_FIRST_EQUIPPED", "INVSLOT_LAST_EQUIPPED",
                "CreateFrame", "time", "PixelUtil", "GetPhysicalScreenSize", "GameTooltip",
                -- ChatThrottleLib is a plain global, not a LibStub library, and the harness both
                -- reads and writes it: run.lua relaxes the start-up clamp on its own instance, and
                -- raidsim.lua pre-seeds one per simulated client.
                "ChatThrottleLib",
                -- Tests stub and mutate these; the addon treats them as read-only client/neighbour
                -- globals, so they stay in read_globals for addon files.
                "C_UnitAuras", "C_AddOns", "C_TooltipInfo", "C_LootHistory", "C_PartyInfo", "RCLootCouncil", "RCLootCouncilML",
                "GetBuildInfo", "geterrorhandler", "print", "GetWeaponEnchantInfo", "C_PaperDollInfo",
                "INVSLOT_MAINHAND", "INVSLOT_OFFHAND", "INVSLOT_RANGED",
                "CompactRaidFrameManager", "SLASH_KARTBREAK1" },
}

-- Each locale refresher re-reads KART.L (`local L = KART.L`) so a language switch does not
-- keep the table captured at file load. That shadows the file-level L on purpose. It was one
-- function in MainFrame.lua before the settings cards moved to SettingsUI.lua.
files["MainFrame.lua"] = { ignore = { "431" } }
files["SettingsUI.lua"] = { ignore = { "431" } }

globals = {
    -- SavedVariables
    "KART_Settings", "KART_Profiles", "KART_PlayerCache", "KART_RCOwed",
    "KART_LootHistory", "KART_LootHistoryEpoch", "KART_LootHistoryDeleted",
    "KART_LCSession", "KART_Probe",
    "KART_CLIENT_FOREVER",
    -- Named frames created by the addon and reached through _G
    "KART_GearScanTooltip",
    -- Addon-owned slash command registration
    "SLASH_KART1", "SLASH_KARTBREAK1",
    -- Blizzard-provided table that addons are expected to add entries to, not just read
    "SlashCmdList",
    -- Blizzard-provided table that addons are expected to add named popups to, not just read
    "StaticPopupDialogs",
}

read_globals = {
    -- Libraries
    "LibStub", "NSAPI",
    -- WoW string/table aliases
    "strmatch", "wipe", "time", "date", "GetServerTime",
    -- Core API
    "CreateFrame", "UIParent", "GameTooltip", "GameFontHighlightSmall", "Item", "PixelUtil",
    "TooltipComparisonManager", "GameTooltip_SuppressAutomaticCompareItem",
    "InCombatLockdown", "IsShiftKeyDown", "IsControlKeyDown", "IsAltKeyDown",
    "IsMouseButtonDown",
    "IsModifiedClick", "HandleModifiedItemClick",
    "tInsertUnique", "tDeleteItem", "tIndexOf",
    "C_ClassColor", "GetClassColor", "GetClassColorObj",
    "ChatEdit_InsertLink",
    -- Secret values (Midnight): data the client refuses to let an addon read. Absent on older
    -- clients, which is why KAUtil.IsSecret tests for it rather than calling it outright.
    "issecretvalue",
    -- Addon restrictions (Midnight): what an addon may do during an encounter or a M+ run. Read at
    -- load to seed KASC's gate, and absent on older clients for the same reason as issecretvalue.
    "C_RestrictedActions",
    "GetCursorInfo", "CreateColor", "ReloadUI", "SetCVar",
    "C_Timer", "C_PartyInfo", "C_BattleNet", "C_Container", "C_UnitAuras", "C_LootHistory",
    "C_Secrets",
    -- Encounter Journal (Notes.lua default order)
    "EJ_GetNumTiers", "EJ_GetEncounterInfoByIndex", "EJ_GetInstanceForMap",
    "EJ_GetInstanceByIndex", "EJ_SelectTier", "EJ_GetInstanceInfo", "EJ_SelectInstance",
    -- NSRT OptionalDep globals (Reminders table + Reloe Load & Send)
    "NSRT", "NorthernSkyRaidTools",
    -- Boss-mod OptionalDeps (break timer hooks; nil when the addon is not loaded)
    "BigWigsLoader", "DBM",
    -- Drag-reorder drop target (Notes panel)
    "GetMouseFoci", "GetCursorPosition",
    -- Asked for by the council panel's rank column, which needs the guild roster fetched (B124).
    "C_GuildInfo",
    "UISpecialFrames", "UIErrorsFrame", "ShoppingTooltip1", "ShoppingTooltip2",
    -- Unit / group API
    "UnitName", "UnitFullName", "UnitGUID", "UnitExists", "UnitClass", "UnitIsPlayer", "UnitOwnerGUID",
    "UnitIsGroupLeader", "UnitIsGroupAssistant", "UnitTokenFromGUID", "UnitPosition",
    "UnitIsUnit", "UnitIsConnected", "UnitIsDeadOrGhost", "UnitInRange", "UnitGroupRolesAssigned", "GetPartyAssignment",
    "UnitCanAttack", "UnitAffectingCombat", "UnitDetailedThreatSituation",
    "UnitHealth", "UnitHealthMax", "UnitHealthPercent", "UnitHealthMissing",
    "UnitGetTotalAbsorbs", "UnitGetTotalHealAbsorbs",
    "AbbreviateNumbers", "C_StringUtil", "C_CurveUtil", "CurveConstants",
    "IsInRaid", "IsInGroup", "IsInGuild", "IsInGuildGroup", "UnitIsInMyGuild", "IsInInstance", "GetNumGroupMembers", "GetNumSubgroupMembers",
    "Ambiguate", "GetGuildInfo", "PromoteToAssistant", "UninviteUnit",
    "ClearOverrideBindings", "SetOverrideBindingClick", "GetReadyCheckStatus", "ConfirmReadyCheck",
    "GetRealmName", "GetNormalizedRealmName", "GetLocale", "GetInstanceInfo", "GetRaidDifficultyID", "GetDifficultyInfo",
    "GetScreenWidth",
    "IsEncounterInProgress",
    "GetGuildRosterInfo", "GetNumGuildMembers", "GuildControlGetNumRanks", "GuildControlGetRankName",
    "C_SpecializationInfo", "GetSpecializationInfoByID", "C_Spell", "SOUNDKIT", "PlaySound",
    "C_VoiceChat", "C_TTSSettings",
    "GetMacroIndexByName", "EditMacro", "CreateMacro", "InitiateRolePoll",
    -- Items / trade
    "GetInventoryItemLink", "GetInventoryItemDurability", "GetAverageItemLevel", "GetWeaponEnchantInfo",
    "INVSLOT_FIRST_EQUIPPED", "INVSLOT_LAST_EQUIPPED",
    "C_PaperDollInfo", "INVSLOT_MAINHAND", "INVSLOT_OFFHAND", "INVSLOT_RANGED",
    "CheckInteractDistance", "InitiateTrade", "GetTradePlayerItemLink", "GetTradeTargetItemLink",
    "GetTradePlayerItemInfo", "ClickTradeButton", "ClearCursor", "CursorHasItem",
    "TradeFrame", "TradeFrameRecipientNameText", "TradeFrameTradeButton",
    "TradeFrameCancelButton", "issecurevariable", "issecure", "GetMouseFoci", "RCLootCouncil",
    "ChatEdit_InsertLink",
    "LE_GAME_ERR_TRADE_COMPLETE", "ERR_TRADE_COMPLETE", "MAX_TRADE_ITEMS",
    "GameFontNormal",
    -- Loot rolls
    "GetLootRollItemLink", "GetLootRollItemInfo", "RollOnLoot", "ConfirmLootRoll",
    "LOOT_ROLL_TYPE_PASS", "LOOT_ROLL_TYPE_NEED", "LOOT_ROLL_TYPE_GREED", "LOOT_ROLL_TYPE_DISENCHANT",
    -- Chat / time / misc
    "SendChatMessage", "GetTime", "GetTimePreciseSec", "LoggingCombat", "hooksecurefunc",
    "geterrorhandler",
    "DEFAULT_CHAT_FRAME", "WorldMapFrame",
    "RegisterStateDriver", "UnregisterStateDriver", "CompactRaidFrameManager_UpdateShown",
    "ColorPickerFrame", "StaticPopup_Show", "AddonCompartmentFrame", "MenuUtil",
    "C_ChatInfo", "C_InstanceEncounter", "C_Item", "ItemLocation", "C_AddOns", "C_ChallengeMode", "C_TransmogCollection",
    "C_EncodingUtil", "Enum",
    "C_MountJournal", "C_PetJournal", "C_ToyBox", "C_TooltipInfo", "C_CVar", "GetBuildInfo",
    "LE_PARTY_CATEGORY_HOME", "LE_PARTY_CATEGORY_INSTANCE",
    -- Global string/color constants
    "YES", "NO", "ACCEPT", "CANCEL", "OKAY", "CLOSE", "UNKNOWN", "ENCHANTED_TOOLTIP",
    "ITEM_CLASSES_ALLOWED", "ITEM_SOULBOUND", "BIND_TRADE_TIME_REMAINING", "LIST_DELIMITER",
    "LOCALIZED_CLASS_NAMES_MALE", "LOCALIZED_CLASS_NAMES_FEMALE",
    "ITEM_ACCOUNTBOUND", "ITEM_BNETACCOUNTBOUND", "ITEM_ACCOUNTBOUND_UNTIL_EQUIP",
    "INT_SPELL_DURATION_HOURS", "INT_SPELL_DURATION_MIN", "INT_SPELL_DURATION_SEC",
    "CLASS_ICON_TEXCOORDS", "RAID_CLASS_COLORS", "ITEM_QUALITY_COLORS",
}
