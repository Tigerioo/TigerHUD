-- Unified media asset resolver (addon-name agnostic Bronze artwork + optional LibSharedMedia-3.0).
local addonName, TigerHUD = ...

local BASE = "Interface\\AddOns\\" .. (addonName or "TigerHUD") .. "\\Media\\"
local Media = {}
TigerHUD.Media = Media

Media.BRONZE_DIR = BASE .. "Bronze\\"

function Media.Bronze(name)
    if type(name) ~= "string" then return nil end
    if name:match("%.tga$") then return Media.BRONZE_DIR .. name end
    return Media.BRONZE_DIR .. name .. ".tga"
end

function Media.StatusBarTexture(key)
    local stub = _G.LibStub
    if stub and type(key) == "string" then
        local ok, lsm = pcall(stub, "LibSharedMedia-3.0", true)
        if ok and lsm and type(lsm.Fetch) == "function" then
            local fetchedOk, path = pcall(lsm.Fetch, lsm, "statusbar", key, true)
            if fetchedOk and type(path) == "string" and path ~= "" then return path end
        end
    end
    return Media.Bronze("BarFill")
end

do
    local stub = _G.LibStub
    if stub then
        local ok, lsm = pcall(stub, "LibSharedMedia-3.0", true)
        if ok and lsm and type(lsm.Register) == "function" then
            pcall(lsm.Register, lsm, "statusbar", "TigerHUD Bronze", Media.Bronze("BarFill"))
        end
    end
end
