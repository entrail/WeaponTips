-- WoW Forever (Retail 12.x engine): the same addon files booted against
-- the Forever API shape (m.UseForeverAPI - classic spell / item / skill
-- window / coin globals removed, C_ twins, skills looked up BY ID), plus
-- the Forever rule changes in Data.lua.
local T = _G.WT_TEST
local test, assertEqual, assertTrue, assertFalse =
    T.test, T.assertEqual, T.assertTrue, T.assertFalse

local AXE1, AXE2, MACE2, POLEARM, SWORD1 = 0, 1, 5, 6, 7
local GREEN, YELLOW, RED = "0.4,0.9,0.4", "1,0.82,0", "1,0.35,0.35"

local function color(line)
    return line.r .. "," .. line.g .. "," .. line.b
end

local function item(subclass) return 9000 + subclass end

local function bootChar(opts)
    return T.boot(opts.flavor or "Forever", function(m)
        m.state.class = opts.class or "WARRIOR"
        m.state.faction = opts.faction or "Alliance"
        m.state.skillsByID = opts.skillsByID or {}
        for _, sub in ipairs({ AXE1, AXE2, MACE2, POLEARM, SWORD1 }) do
            m.state.items[item(sub)] = { classID = 2, subClassID = sub }
        end
        if opts.setup then opts.setup(m) end
    end)
end

test("forever: boots without any classic global", function()
    local B = bootChar({})
    assertTrue(B.ns.isForever, "flavor detected")
    assertEqual(B.env.GetSpellInfo, nil, "mock really is the Forever shape")
    assertEqual(B.env.GetSkillLineInfo, nil, "no skill window api")
    assertEqual(#B.m.__prints, 0, "silent boot")
end)

test("forever: green line from the skill line id, no name matching", function()
    local B = bootChar({ skillsByID = { [43] = { rank = 57, max = 60 } } })
    local lines = B.m.HoverItem(item(SWORD1))
    assertEqual(#lines, 1, "exactly one line")
    assertEqual(lines[1].left, "You can use this weapon (57/60).", "rank from skill 43")
    assertEqual(color(lines[1]), GREEN, "green color")

    -- live lookup, no cache: a skill-up shows on the very next hover
    B.m.state.skillsByID[43].rank = 58
    assertEqual(B.m.HoverItem(item(SWORD1))[1].left, "You can use this weapon (58/60).",
        "no stale cache")
end)

test("forever: a skill learned after login turns green at once", function()
    local B = bootChar({})
    assertEqual(color(B.m.HoverItem(item(POLEARM))[1]), YELLOW, "not learned yet")
    B.m.state.skillsByID[229] = { rank = 1, max = 100 }
    local lines = B.m.HoverItem(item(POLEARM))
    assertEqual(lines[1].left, "You can use this weapon (1/100).", "learned at the trainer")
end)

test("forever: static skill data without a rank is not a known skill", function()
    local B = bootChar({ skillsByID = { [44] = { rank = 0, max = 0 } } })
    local lines = B.m.HoverItem(item(AXE1))
    assertEqual(color(lines[1]), YELLOW, "0/0 is not mine -> still trainable")
end)

test("forever: rankless green when only the spellbook knows the proficiency", function()
    local B = bootChar({ class = "WARLOCK", setup = function(m)
        m.state.knownSpells[201] = true
    end })
    local lines = B.m.HoverItem(item(SWORD1))
    assertEqual(#lines, 1, "one green line")
    assertEqual(lines[1].left, "You can use this weapon.", "via C_SpellBook.IsSpellKnown")
end)

test("forever: yellow lines, cost through C_CurrencyInfo", function()
    local B = bootChar({ faction = "Horde" })
    local lines = B.m.HoverItem(item(AXE1))
    assertEqual(#lines, 2, "city line + cost line")
    assertEqual(lines[1].left, "Can be trained in: Orgrimmar", "horde city")
    assertEqual(lines[2].left, "Training cost: 1000c", "coin string twin")
end)

test("forever: rogues can learn one-handed axes (era: red)", function()
    local F = bootChar({ class = "ROGUE" })
    local lines = F.m.HoverItem(item(AXE1))
    assertEqual(lines[1].left, "Can be trained in: Ironforge", "trainable on Forever")
    assertEqual(color(lines[1]), YELLOW)
    assertEqual(color(F.m.HoverItem(item(AXE2))[1]), RED, "two-handed axes stay red")

    local E = bootChar({ class = "ROGUE", flavor = "Vanilla" })
    assertEqual(color(E.m.HoverItem(item(AXE1))[1]), RED, "era rules untouched")
end)

test("forever: shaman two-handers come from the weapon master, not a talent", function()
    local F = bootChar({ class = "SHAMAN", faction = "Horde" })
    local lines = F.m.HoverItem(item(MACE2))
    assertEqual(lines[1].left, "Can be trained in: Thunder Bluff", "trainer city")
    assertEqual(#lines, 2, "city + cost, no talent hint")

    local E = bootChar({ class = "SHAMAN", flavor = "Vanilla" })
    assertEqual(E.m.HoverItem(item(MACE2))[1].left,
        "Requires the shaman talent 'Two-Handed Axes and Maces'.", "era keeps the talent hint")
end)

test("forever: druid polearms stay red (client table proves nothing)", function()
    local B = bootChar({ class = "DRUID" })
    assertEqual(color(B.m.HoverItem(item(POLEARM))[1]), RED)
end)

test("forever: a secret tooltip payload is skipped, not compared", function()
    local B = bootChar({ setup = function(m)
        m.Enum.TooltipDataType = { Item = 17 }
        m.TooltipDataProcessor = {
            AddTooltipPostCall = function(_, fn) m.__tdp = fn end,
        }
    end })
    B.m.GameTooltip.__lines = {}
    B.m.__tdp(B.m.GameTooltip, { id = B.m.SECRET }) -- must not throw
    assertEqual(#B.m.GameTooltip.__lines, 0, "nothing added")
    B.m.__tdp(B.m.GameTooltip, { id = item(AXE1) })
    assertEqual(B.m.GameTooltip.__lines[1].left, "Can be trained in: Ironforge", "normal ids work")
end)

test("era: the by-id lookup is never used while the skill window exists", function()
    local B = T.boot("Vanilla", function(m)
        m.state.items[item(SWORD1)] = { classID = 2, subClassID = SWORD1 }
        m.state.skills = {
            { header = "Weapon Skills", expanded = true },
            { name = "Spell201", rank = 57, max = 300 },
        }
        -- an Era client that grew C_SkillInfo must keep its proven scan
        m.C_SkillInfo = { GetSkillLineInfoByID = function() error("not on era") end }
    end)
    assertEqual(B.m.HoverItem(item(SWORD1))[1].left, "You can use this weapon (57/300).")
end)

-- ------------------------------------------------------------ detection
-- Build 1.60.1.70170 moved Forever's WOW_PROJECT_ID from 1 (MAINLINE) to
-- 18 (WOW_PROJECT_CAMELOT); the old MAINLINE test silently fell back to
-- the Era rules. The Interface number decides, the project id is a second
-- signal. { name, WOW_PROJECT_ID, WOW_PROJECT_CAMELOT, noMainline }
local PROJECT_SHAPES = {
    { "70170+: ID = CAMELOT = 18", 18, 18 },
    { "up to 70124: ID = MAINLINE = 1", 1, nil },
    { "constant renamed: ID 18, no CAMELOT", 18, nil },
    { "MAINLINE undefined", 18, 18, true },
    { "ID = CLASSIC (2)", 2, nil },
    { "unknown future ID", 99, nil },
    { "ID nil", nil, nil },
}

for _, shape in ipairs(PROJECT_SHAPES) do
    test("forever: detected by Interface 160xx with " .. shape[1], function()
        local function setup(m)
            m.WOW_PROJECT_ID, m.WOW_PROJECT_CAMELOT = shape[2], shape[3]
            if shape[4] then m.WOW_PROJECT_MAINLINE = nil end
        end
        local R = bootChar({ class = "ROGUE", faction = "Horde", setup = setup })
        assertTrue(R.ns.isForever, "isForever")
        assertFalse(R.ns.isTBC, "not TBC")
        assertEqual(R.m.HoverItem(item(AXE1))[1].left, "Can be trained in: Orgrimmar",
            "Forever rule: rogue 1H axes")
        local S = bootChar({ class = "SHAMAN", faction = "Horde", setup = setup })
        assertEqual(S.m.HoverItem(item(MACE2))[1].left, "Can be trained in: Thunder Bluff",
            "Forever rule: shaman 2H from the weapon master")
    end)
end

-- The rule itself, one plain boot per row. Every row boots the classic
-- API shape, so a "not Forever" row cannot trip over a missing global.
-- Interface band 16000 (inclusive) to 20000 (exclusive), or WOW_PROJECT_ID
-- 18 with or without the WOW_PROJECT_CAMELOT constant.
-- { Interface, WOW_PROJECT_ID, WOW_PROJECT_CAMELOT, isForever, why };
-- ID nil = no WOW_PROJECT_* constant at all.
local RULE = {
    { 16001, 18, 18, true, "live, 70170+" },
    { 16001, 1, nil, true, "builds up to 70124" },
    { 16000, 1, nil, true, "lower edge" },
    { 19999, 1, nil, true, "upper edge" },
    { 15999, 1, nil, false, "below the band" },
    { 20000, 1, nil, false, "upper bound exclusive" },
    { 26001, 18, 18, true, "project id, out of band" },
    { 26001, 18, nil, true, "literal 18: constant renamed" },
    { 26001, 1, nil, false, "MAINLINE is no signal" },
    { 26001, nil, nil, false, "no constants" },
    { 11509, 2, nil, false, "Classic Era" },
    { 20506, 5, nil, false, "TBC Anniversary" },
    { 120100, 1, nil, false, "Retail" },
}

for _, row in ipairs(RULE) do
    local iface, id, camelot, want, why = unpack(row, 1, 5)
    test(string.format("detection: Interface %d, ID %s, CAMELOT %s -> %s (%s)", iface,
        tostring(id), tostring(camelot), want and "Forever" or "not Forever", why), function()
        local B = T.boot("Vanilla", function(m)
            -- "1.60.1" from 16001; the mock appends localizedVersion + buildType
            m.__build = { string.format("%d.%d.%d", math.floor(iface / 10000),
                math.floor(iface / 100) % 100, iface % 100), "70205", "Oct 2 2026", iface }
            m.WOW_PROJECT_ID, m.WOW_PROJECT_CAMELOT = id, camelot
            if id == nil then
                m.WOW_PROJECT_MAINLINE, m.WOW_PROJECT_CLASSIC = nil, nil
                m.WOW_PROJECT_BURNING_CRUSADE_CLASSIC = nil
            end
        end)
        assertEqual(select("#", B.m.GetBuildInfo()), 6, "six GetBuildInfo values")
        assertEqual(B.ns.isForever, want, "ns.isForever")
    end)
end

test("forever: settings category keeps the delegate's numeric id", function()
    local B = bootChar({ setup = function(m)
        m.Settings.RegisterVerticalLayoutCategory = function(name)
            local cat = { ID = 42, name = name }
            function cat:GetID() return self.ID end
            m.__category = cat
            return cat, { AddInitializer = function() end }
        end
        -- C_SettingsUtil.OpenSettingsPanel(openToCategoryID: number, nilable)
        m.Settings.OpenToCategory = function(id)
            assert(id == nil or type(id) == "number", "OpenSettingsPanel wants a number, got " .. type(id))
            m.__opened = id
        end
    end })
    assertEqual(B.m.__category.ID, 42, "category.ID untouched on Forever")
    B.m.SlashCmdList.WEAPONTIPS()
    assertEqual(B.m.__opened, 42, "/weapontips opens the numeric id")
end)

test("era/tbc/retail: Interface 115xx / 205xx / 12xxxx never look like Forever", function()
    local V = T.boot("Vanilla")
    assertFalse(V.ns.isForever, "Era 11509")
    assertFalse(V.ns.isTBC, "Era is not TBC")
    local B = T.boot("TBC")
    assertFalse(B.ns.isForever, "TBC 20506")
    assertTrue(B.ns.isTBC, "TBC detected")
    -- the MAINLINE id is no Forever signal any more
    local R = T.boot("Vanilla", function(m)
        m.WOW_PROJECT_ID = 1
        m.__build = { "12.1.0", "69933", "Sep 1 2026", 120100 }
    end)
    assertFalse(R.ns.isForever, "Retail 120100")
end)
