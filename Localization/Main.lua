-----------------------------------------
-- The localization of this addon makes no sense whatsoever.
-- Core_xxXX files provide full UI texts, even in English. Just to have them all in one place.
-----------------------------------------

-----------------------------------------
-- LOCALIZED GLOBAL VARIABLES
-----------------------------------------

local data = {}
local mt = {__index = function(self, key)
		if type(key) == "number" then return end
		self[key] = key
		return key
	end}
local type = type

-----------------------------------------
-- FUNCTIONS
-----------------------------------------

-- This file loads before CGESO.lua. Publish the one CGV table early so
-- GuideViewer is not its own global. CGESO.lua adopts this same table.
local CGV = _G.CGV
if not CGV then
	CGV = {}
	_G.CGV = CGV
	CGV._fromLocalization = true
end

local function GuideViewer(name, locale, translations)
	if type(translations) == "function" then translations = translations() end
	if type(translations) == "string" then
		-- oh crap, parse the monster.
		local arr = {}
		local function grab(txt)
			local k, v = txt:gsub("%s*//.*$", ""):match("^%s*(.-)%s*===%s*(.-)%s*$")
			if k and v then 
				arr[k] = v
			end
		end
		translations:gsub("(.-)\n", grab)
		translations = arr
	end

	if not data[name] then
		data[name] = {}
	end
	setmetatable(data[name], mt)

	if locale then
		data[name] = translations
	end

	return data[name]
end
CGV.GuideViewer = GuideViewer
