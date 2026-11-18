-- First file in the TOC. Flags WoW Forever before any other file runs.
--
-- Forever is interface 16001 (game type camelot), the 12.1 engine with vanilla
-- content. Retail is 120xxx. The ranges do not meet. Fail-open: an unreadable
-- interface number leaves the retail path, so a stub or a future client cannot
-- disable the addon by accident.
local _, KART = ...
if type(GetBuildInfo) ~= "function" then return end
local iface = select(4, GetBuildInfo())
if type(iface) == "number" and iface >= 16000 and iface < 20000 then
    KART.IS_FOREVER = true
    -- KAGS has no addon table. It reads this at call time, so a retail
    -- client (and the test suite) never takes the Forever slot list.
    KART_CLIENT_FOREVER = true
end
