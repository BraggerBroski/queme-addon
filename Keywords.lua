-- Que Me: battleground words in every client language, so the addon can read
-- chat and Group Finder listings no matter what language they were written in.
local _, ns = ...

ns.BGS = {
    { key = "WSG", bit = 1, name = "Warsong Gulch",     minLevel = 10, teamSize = 10 },
    { key = "AB",  bit = 2, name = "Arathi Basin",      minLevel = 20, teamSize = 15 },
    { key = "DI",  bit = 4, name = "Darkspear Islands", minLevel = 30, teamSize = 15 },
    { key = "AV",  bit = 8, name = "Alterac Valley",    minLevel = 50, teamSize = 40 },
}

-- Short codes are matched as whole words only ("ab" will not match "about").
-- Long names are matched anywhere in the message. Everything is compared lower-case;
-- non-Latin words are listed in the forms players usually type them.
ns.BG_WORDS = {
    WSG = {
        short = { "wsg", "ws", "warsong", "kss", "ksg", "gdc", "ggg", "fcg", "всг", "вс", "пв", "ws", "战歌", "戰歌", "전노" },
        long  = {
            "warsong gulch", "kriegshymnenschlucht", "kriegshymnen", "goulet des chanteguerres", "chanteguerre",
            "garganta grito de guerra", "grito de guerra", "ravina brado guerreiro", "brado guerreiro",
            "forra cantaguerra", "cantaguerra", "ущелье песни войны", "Ущелье Песни Войны", "песни войны",
            "전쟁노래 협곡", "전쟁노래", "战歌峡谷", "戰歌峽谷",
        },
    },
    AB = {
        short = { "ab", "arathi", "ba", "аб", "арати", "阿拉希", "아라시" },
        long  = {
            "arathi basin", "arathibecken", "bassin d'arathi", "bassin arathi", "cuenca de arathi",
            "bacia arathi", "bacino d'arathi", "низина арати", "Низина Арати", "아라시 분지", "阿拉希盆地",
        },
    },
    -- UNVERIFIED: Darkspear Islands is new in WoW Forever. Only the English name comes from
    -- a guide (warcrafttavern.com/forever/guides/pvp). The other languages are guessed from
    -- how each client spells "Darkspear" elsewhere; replace them once players confirm.
    DI = {
        short = { "di", "dsi", "darkspear", "ди", "暗矛", "검은창" },
        long  = {
            "darkspear islands", "darkspear isles", "dunkelspeer", "sombrelance", "lanza negra",
            "lança negra", "lanciascura", "острова черного копья", "Острова Черного Копья", "черного копья",
            "черное копье", "검은창 섬", "暗矛群岛", "暗矛群島",
        },
    },
    AV = {
        short = { "av", "alterac", "ав", "альтерак", "奥山", "奧山", "알터랙" },
        long  = {
            "alterac valley", "alteractal", "vallée d'alterac", "vallee d'alterac", "valle de alterac",
            "vale alterac", "vale de alterac", "valle d'alterac", "альтеракская долина", "Альтеракская долина",
            "알터랙 계곡", "奥特兰克山谷", "奧特蘭克山谷",
        },
    },
}

-- Generic "battleground" words. A message that says one of these but no specific BG
-- counts as "any battleground".
ns.ANY_BG_WORDS = {
    short = { "bg", "bgs", "pvp", "бг", "пвп", "战场", "戰場", "전장" },
    long  = { "battleground", "schlachtfeld", "champ de bataille", "campo de batalla", "campo de batalha",
              "campo di battaglia", "поле боя", "поля боя" },
}

-- Words that mean "I can queue you / I am in a capital and will queue".
ns.QUEUER_WORDS = {
    "can q", "can queue", "can que", "will q", "will queue", "will que", "queuing", "queueing", "queing",
    "q'ing", "qing", "in org", "in sw", "in if", "in uc", "in tb", "in darn", "inv for", "lfm",
    "kann q", "kann anmelden", "melde an", "je peux q", "je tag", "puedo q", "posso q", "могу встать",
    "встаю", "собираю", "可以排", "排队", "排隊", "큐 잡",
}

-- Words that mean "I need someone to queue me".
ns.SEEKER_WORDS = {
    "need q", "need queue", "need que", "need a q", "lf q", "lf queue", "lf que", "lfg", "pls q", "plz q",
    "someone q", "anyone q", "can someone q", "can anyone q", "brauche q", "suche q", "cherche q",
    "busco q", "nesecito q", "necesito q", "preciso q", "нужен", "ищу", "кто встанет", "求组", "求排",
    "구함", "qm", "queue me", "que me", "q me", "kann mich jemand", "quelqu'un peut",
}

-- Group Finder category names that mean battlegrounds / PvP, in every client language.
ns.PVP_CATEGORY_WORDS = {
    "battleground", "pvp", "schlachtfeld", "champs de bataille", "champ de bataille", "jcj",
    "campos de batalla", "campo de batalla", "jcj", "campos de batalha", "jxj", "campi di battaglia",
    "поля боя", "поле боя", "пвп", "전장", "战场", "戰場",
}

ns.CLIENT_LANGUAGES = { "enUS", "enGB", "deDE", "frFR", "esES", "esMX", "ptBR", "itIT", "ruRU", "koKR", "zhCN", "zhTW" }
