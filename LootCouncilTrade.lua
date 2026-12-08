local addonName, KART = ...
if KART.IS_FOREVER then return end

KART.LCTrade = KART.LCTrade or {}
local LCTrade = KART.LCTrade
local LCSession = KART.LCSession

-- Who still trades, who is owed, and who is holding the wrong copy.
-- Pure read of CL_GIVEN and CL_HELD. No frame, no timer, no locale string.
-- The award winner and the physical winner are different people:
-- CL_GIVEN names the council winner and the item holder, CL_HELD names
-- winner.playerGUID, the character who looted the copy.

local function DropOrder(state)
    local order = {}
    local seen
    local log = state.log or {}
    for i = 1, #log do
        local ev = log[i]
        if not ev.skipped and ev.kind == "CL_OPENED" and type(ev.drops) == "table" then
            order = {}
            seen = {}
            for d = 1, #ev.drops do
                local drop = ev.drops[d]
                if type(drop) == "table" then
                    local key
                    if type(drop.itemID) == "number" and type(drop.copy) == "number" and LCSession.DropKey then
                        key = LCSession.DropKey(drop.itemID, drop.copy, ev.encounter, ev.killedAt)
                    end
                    if type(key) ~= "string" then key = drop.dropKey end
                    if type(key) == "string" and key ~= "" and not seen[key] then
                        seen[key] = true
                        order[#order + 1] = key
                    end
                end
            end
        end
    end
    return order
end

-- nil when this client has nothing to show for the drop.
local function Classify(state, dropKey, myGUID)
    local award = LCSession.Award(state, dropKey)
    if not award then return nil end
    if award.winnerGUID == award.holderGUID then return nil end
    if myGUID == award.winnerGUID then
        return "owed", {
            dropKey = dropKey,
            holderGUID = award.holderGUID,
            winnerGUID = award.winnerGUID,
        }
    end
    if myGUID ~= award.holderGUID then return nil end
    local held = LCSession.Held(state, dropKey)
    if not held then return nil end
    if held.playerGUID == myGUID then
        return "trade", {
            dropKey = dropKey,
            winnerGUID = award.winnerGUID,
            holderGUID = award.holderGUID,
            deadline = held.deadline,
        }
    end
    return "notHeld", {
        dropKey = dropKey,
        holderGUID = award.holderGUID,
        playerGUID = held.playerGUID,
    }
end

function LCTrade.Rows(state, myGUID)
    local out = { trade = {}, owed = {}, notHeld = {} }
    if type(state) ~= "table" or type(myGUID) ~= "string" then return out end
    if not LCSession or not LCSession.Award then return out end
    local order = DropOrder(state)
    for i = 1, #order do
        local kind, row = Classify(state, order[i], myGUID)
        if kind then
            local list = out[kind]
            list[#list + 1] = row
        end
    end
    return out
end
