-- Que Me: battleground history. One line per battleground you played, kept after
-- the full scoreboard is pruned.
local _, ns = ...
local QM = ns.QM

local MAX_HISTORY = 500

-- Add the match at fp to my history, once. Returns the entry, or nil when I'm
-- not on its scoreboard.
function QM:AddHistory(fp, m)
    local H = self.S and self.S.history
    if not H or not m or not m.rows then return nil end
    for _, e in ipairs(H) do if e.fp == fp then return e end end
    local mine
    local n, rankDmg, rankHeal = #m.rows, 1, 1
    for _, r in ipairs(m.rows) do
        if self:IsMe(r.n) then mine = r end
    end
    if not mine then return nil end
    for _, r in ipairs(m.rows) do
        if r ~= mine then
            if (r.dmg or 0) > (mine.dmg or 0) then rankDmg = rankDmg + 1 end
            if (r.heal or 0) > (mine.heal or 0) then rankHeal = rankHeal + 1 end
        end
    end
    local e = {
        fp = fp, t = m.t or self:Now(), bg = m.bg, won = (mine.f == m.win), br = m.br,
        dmg = mine.dmg or 0, heal = mine.heal or 0, kb = mine.kb or 0, hk = mine.hk or 0, d = mine.d or 0,
        n = n, rd = rankDmg, rh = rankHeal, class = mine.c,
        honor = mine.hon and mine.hon > 0 and math.floor(mine.hon) or nil,   -- the scoreboard's count
        obj = m.myObj,   -- my objective columns, when the game shows them
    }
    -- Honor and reputation actually gained in this battleground, end-of-match
    -- bonus included, are filled in as it arrives (see Honor.lua).
    if self.LinkHonorToHistory then self:LinkHonorToHistory(e) end
    H[#H + 1] = e
    table.sort(H, function(a, b) return (a.t or 0) > (b.t or 0) end)
    while #H > MAX_HISTORY do table.remove(H) end
    return e
end

function QM:InitHistory()
    self.S.history = self.S.history or {}
    -- First run: fill in from the scoreboards still stored.
    if not self.db.historyInit then
        self.db.historyInit = true
        for fp, m in pairs(self.S.matches) do
            if m.mine and m.complete then self:AddHistory(fp, m) end
        end
    end
end

-- History entries matching a filter: bg ("ALL" or key), period ("ALL", "WEEK", "TODAY").
function QM:HistoryRows(bg, period)
    local out = {}
    local since = 0
    if period == "WEEK" then since = self:WeekStart()
    elseif period == "TODAY" then since = self:Now() - 86400 end
    for _, e in ipairs(self.S.history or {}) do
        if (bg == "ALL" or e.bg == bg) and (e.t or 0) >= since then out[#out + 1] = e end
    end
    return out
end

-- Totals for a list of entries, newest first.
function QM:HistorySummary(rows)
    local s = { games = #rows, wins = 0, dmg = 0, heal = 0, kb = 0, hk = 0, d = 0, streak = 0, best = 0,
        honor = 0, honorGames = 0, rep = 0, repGames = 0 }
    for _, e in ipairs(rows) do
        if e.won then s.wins = s.wins + 1 end
        if e.honor then s.honor, s.honorGames = s.honor + e.honor, s.honorGames + 1 end
        if e.rep then s.rep, s.repGames = s.rep + e.rep, s.repGames + 1 end
        s.dmg, s.heal, s.kb, s.hk, s.d = s.dmg + e.dmg, s.heal + e.heal, s.kb + e.kb, s.hk + e.hk, s.d + e.d
    end
    -- Current streak counts back from the newest game; best is the longest run.
    local counting, run = true, 0
    for _, e in ipairs(rows) do
        if counting then
            if e.won then s.streak = s.streak + 1 else counting = false end
        end
    end
    for i = #rows, 1, -1 do
        if rows[i].won then run = run + 1; s.best = math.max(s.best, run) else run = 0 end
    end
    return s
end

-- Is the match verified (counted on the leaderboard)? nil when the scoreboard is gone.
function QM:HistoryStatus(e)
    local m = self.S.matches[e.fp]
    if (m and m.ok) or self.S.seen[e.fp] then return true end
    if not m then return nil end
    return false
end
