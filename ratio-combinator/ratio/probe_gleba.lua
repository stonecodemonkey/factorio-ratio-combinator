-- /ratio-probe gleba: reads Gleba's production statistics, touches nothing, safe in
-- a real save. For outreach numbers: how much each item is made and used, how flat
-- the flows are, how much spoils, whether any pentapods hatched (kill statistics),
-- the machines there, and the Ratio combinators running there and what they read.
-- Writes script-output/ratio-probe-gleba.txt (the report) and
-- script-output/ratio-probe-gleba.csv (per-sample series, for charts).
local program = require("ratio/program")

local M = {}

local TXT, CSV = "ratio-probe-gleba.txt", "ratio-probe-gleba.csv"

-- Items watched for the flat-line series, besides the ten most made.
local WATCH = {
  "pentapod-egg", "nutrients", "bioflux", "jelly", "jellynut", "jellynut-seed", "yumako",
  "yumako-mash", "yumako-seed", "spoilage", "agricultural-science-pack", "carbon-fiber",
  "bioplastic", "iron-bacteria", "copper-bacteria", "iron-ore", "copper-ore",
}
local MACHINES = { "agricultural-tower", "biochamber", "heating-tower", "captive-biter-spawner", "assembling-machine-3" }

local P = defines.flow_precision_index
-- Windows for the summary: name, precision, minutes the window covers.
local WINDOWS = {
  { "10 min", P.ten_minutes, 10 },
  { "1 h", P.one_hour, 60 },
  { "10 h", P.ten_hours, 600 },
  { "50 h", P.fifty_hours, 3000 },
}
-- Series: each precision has 300 samples over its window.
local SERIES = {
  { "1h", P.one_hour, 60 },
  { "10h", P.ten_hours, 600 },
}

local function qualities()
  local list = {}
  for name in pairs(prototypes.quality) do
    if name ~= "quality-unknown" then list[#list + 1] = name end
  end
  return list
end

function M.run(player)
  local surface = game.surfaces["gleba"]
  if not surface then
    player.print("[Ratio] Gleba probe: no Gleba surface in this save.")
    return
  end
  local force = player.force
  local stats = force.get_item_production_statistics(surface)
  local QUAL = qualities()

  local out = {}
  local function line(s) out[#out + 1] = s end
  local errors = {}

  -- One item, all qualities summed: per-minute average over a precision window.
  local function rate(name, category, precision)
    local total = 0
    for _, q in ipairs(QUAL) do
      local ok, v = pcall(stats.get_flow_count, {
        name = { name = name, quality = q }, category = category, precision_index = precision,
      })
      if ok and type(v) == "number" then total = total + v
      elseif not ok and #errors < 5 then errors[#errors + 1] = name .. "@" .. q .. ": " .. tostring(v) end
    end
    return total
  end
  -- One sample's count, all qualities summed.
  local function sample(name, category, precision, i)
    local total = 0
    for _, q in ipairs(QUAL) do
      local ok, v = pcall(stats.get_flow_count, {
        name = { name = name, quality = q }, category = category, precision_index = precision,
        sample_index = i, count = true,
      })
      if ok and type(v) == "number" then total = total + v end
    end
    return total
  end

  line("Gleba production probe, tick " .. game.tick .. string.format(" (%.1f h played)", game.tick / 216000))
  line("Rates are items per minute, all qualities summed. The game's statistics leave out")
  line("amounts a recipe marks ignored_by_stats (the egg a pentapod egg craft feeds back).")
  line("")

  -- Every item with any flow on Gleba.
  local names = {}
  for name in pairs(stats.input_counts) do names[name] = true end
  for name in pairs(stats.output_counts) do names[name] = true end
  local rows = {}
  for name in pairs(names) do
    if prototypes.item[name] then
      local r = { name = name, made = {}, used = {} }
      local any = false
      for i, w in ipairs(WINDOWS) do
        r.made[i] = rate(name, "input", w[2])
        r.used[i] = rate(name, "output", w[2])
        if r.made[i] ~= 0 or r.used[i] ~= 0 then any = true end
      end
      if any then rows[#rows + 1] = r end
    end
  end
  table.sort(rows, function(a, b) return a.made[3] > b.made[3] end)

  line("== Made / used / net per minute ==")
  local head = string.format("%-28s", "item")
  for _, w in ipairs(WINDOWS) do head = head .. string.format(" | %-26s", w[1] .. " made/used/net") end
  line(head)
  for _, r in ipairs(rows) do
    local s = string.format("%-28s", r.name)
    for i in ipairs(WINDOWS) do
      s = s .. string.format(" | %8.1f %8.1f %8.1f", r.made[i], r.used[i], r.made[i] - r.used[i])
    end
    line(s)
  end
  line("")

  -- Spoilage against everything organic that was made.
  local spoil = rate("spoilage", "input", P.ten_hours)
  local organic = 0
  for _, r in ipairs(rows) do
    local proto = prototypes.item[r.name]
    local ok, ticks = pcall(function() return proto.get_spoil_ticks() end)
    if ok and type(ticks) == "number" and ticks > 0 then organic = organic + r.made[3] end
  end
  -- Measured 2026-12-16: spoilage used far exceeds spoilage made, so items spoiling into
  -- spoilage are not (all) counted as made; this share is a floor, not the waste.
  line(string.format("== Spoilage (10 h) ==\nspoilage made %.1f/min (not every spoiled item is counted); items that spoil made %.1f/min; %.2f%%",
    spoil, organic, organic > 0 and 100 * spoil / organic or 0))
  line("")

  -- Series: the watched items plus the ten most made in the last 10 h.
  local series_names, seen = {}, {}
  for _, n in ipairs(WATCH) do
    if prototypes.item[n] and names[n] then series_names[#series_names + 1] = n; seen[n] = true end
  end
  for i = 1, math.min(10, #rows) do
    if not seen[rows[i].name] then series_names[#series_names + 1] = rows[i].name; seen[rows[i].name] = true end
  end

  helpers.write_file(CSV, "series,minutes_ago,item,made_per_min,used_per_min\n", false)
  line("== How flat (each series: 300 samples; per-sample rates per minute) ==")
  line("Check: 'sum' is the samples' total over the window per minute; it should match 'avg' from the window read.")
  for _, sv in ipairs(SERIES) do
    local label, precision, minutes = sv[1], sv[2], sv[3]
    local per_sample = minutes / 300           -- minutes a sample covers
    line(string.format("-- last %s, a sample every %.0f s --", label, per_sample * 60))
    line(string.format("%-28s %8s %8s %8s %8s %8s %6s %6s %8s", "item", "avg", "sum", "min", "max", "stdev", "cv%", "zeros", "used avg"))
    for _, name in ipairs(series_names) do
      local made, used = {}, {}
      local csv = {}
      for i = 1, 300 do
        made[i] = sample(name, "input", precision, i) / per_sample
        used[i] = sample(name, "output", precision, i) / per_sample
        csv[#csv + 1] = string.format("%s,%.1f,%s,%.2f,%.2f\n", label, (i - 1) * per_sample, name, made[i], used[i])
      end
      helpers.write_file(CSV, table.concat(csv), true)
      local sum, lo, hi, zeros = 0, math.huge, -math.huge, 0
      for i = 1, 300 do
        local v = made[i]
        sum = sum + v
        if v < lo then lo = v end
        if v > hi then hi = v end
        if v == 0 then zeros = zeros + 1 end
      end
      local mean = sum / 300
      local var = 0
      for i = 1, 300 do var = var + (made[i] - mean) ^ 2 end
      local sd = math.sqrt(var / 300)
      local used_mean = 0
      for i = 1, 300 do used_mean = used_mean + used[i] end
      used_mean = used_mean / 300
      line(string.format("%-28s %8.1f %8.1f %8.1f %8.1f %8.1f %6.1f %6d %8.1f", name,
        rate(name, "input", precision), mean, lo, hi, sd, mean > 0 and 100 * sd / mean or 0, zeros, used_mean))
    end
  end
  line("")

  -- Hatching: pentapods the force killed on Gleba, and what the enemy killed there.
  line("== Pentapods and losses (kill statistics on Gleba) ==")
  local function kills(f, title, filter)
    local ks = f.get_kill_count_statistics(surface)
    local any = false
    for name, total in pairs(ks.input_counts) do
      if not filter or name:find(filter) then
        local w = {}
        for i, win in ipairs(WINDOWS) do
          local ok, v = pcall(ks.get_flow_count, { name = name, category = "input", precision_index = win[2], count = true })
          w[i] = ok and v or -1
        end
        line(string.format("%s %-32s total %8d | 10 min %d, 1 h %d, 10 h %d, 50 h %d", title, name, total, w[1], w[2], w[3], w[4]))
        any = true
      end
    end
    if not any then line(title .. " none") end
  end
  -- A hatched egg is a big-wriggler-pentapod-premature, but big strafers and stompers
  -- make those too (dying, and the strafer's projectile), so kills alone can't prove hatches.
  kills(force, "killed by you:", "pentapod")
  local enemy = game.forces.enemy
  -- The enemy force's kills: your buildings and plants, and its own wrigglers that die.
  if enemy then kills(enemy, "killed by the enemy:", nil) end
  line("")

  -- Machines on Gleba.
  line("== Machines on Gleba ==")
  for _, n in ipairs(MACHINES) do
    if prototypes.entity[n] then
      line(string.format("%-24s %d", n, surface.count_entities_filtered({ name = n, force = force })))
    end
  end
  line("")

  -- The Ratio combinators on Gleba and what they read.
  line("== Ratio combinators on Gleba ==")
  local count, flags = 0, {}
  local FLAGS = { "uses_spoiling", "uses_logistics", "uses_flow", "uses_wagon", "uses_trains", "uses_silo", "uses_space" }
  local scripts = {}
  for unit, rec in pairs(storage.combinators or {}) do
    local e = rec.entity
    if e and e.valid and e.surface == surface then
      count = count + 1
      local p = program.program(unit)
      local uses = {}
      for _, f in ipairs(FLAGS) do
        if p and p[f] then
          flags[f] = (flags[f] or 0) + 1
          uses[#uses + 1] = f:sub(6)
        end
      end
      local first = (rec.source or ""):match("^%s*%-%-%s*([^\n]*)") or "(no comment)"
      local key = first .. " [" .. table.concat(uses, ", ") .. "]"
      scripts[key] = (scripts[key] or 0) + 1
    end
  end
  line(count .. " combinators")
  for _, f in ipairs(FLAGS) do
    if flags[f] then line(string.format("  %-16s %d", f:sub(6), flags[f])) end
  end
  line("Scripts by first comment line [built-ins read]:")
  local keys = {}
  for k in pairs(scripts) do keys[#keys + 1] = k end
  table.sort(keys, function(a, b) return scripts[a] > scripts[b] end)
  for _, k in ipairs(keys) do line(string.format("  %3d x %s", scripts[k], k)) end

  if #errors > 0 then
    line("")
    line("== Read errors (first 5) ==")
    for _, e in ipairs(errors) do line(e) end
  end

  helpers.write_file(TXT, table.concat(out, "\n") .. "\n", false)
  player.print("[Ratio] Gleba probe: " .. #rows .. " items, " .. count ..
    " Ratio combinators. Results in script-output/" .. TXT .. " and " .. CSV .. ".")
end

-- /ratio-probe gleba watch [minutes]: a longer, read-only capture (default 60 min).
-- Once a second it finds every premature wriggler on Gleba; each new one is logged
-- with a map link, the eggs held by buildings within 8 tiles of it (a hatch comes out
-- within 5 tiles of what held the egg) and any big strafer or stomper within 40 tiles
-- (they spawn the same wrigglers when they die or fire). Once a minute it logs eggs
-- made and used, new wrigglers by kind, pentapods killed and what the enemy destroyed.
-- Lines are appended as they happen, so a reload mid-run keeps what was written.
-- State in storage.gleba_watch (plain tables only); /ratio-probe gleba stop ends it.
local WATCH_TXT = "ratio-probe-gleba-watch.txt"
local WRIGGLERS = { "small-wriggler-pentapod-premature", "medium-wriggler-pentapod-premature", "big-wriggler-pentapod-premature" }
local ATTACKERS = { "big-strafer-pentapod", "big-stomper-pentapod", "medium-strafer-pentapod", "medium-stomper-pentapod", "small-strafer-pentapod", "small-stomper-pentapod" }
local HOLDERS = { "container", "logistic-container", "assembling-machine", "inserter", "transport-belt", "underground-belt", "splitter", "cargo-wagon", "furnace" }

-- UPS and Ratio's cost: profilers can't be saved, so they live here, not in storage; after a
-- reload the first minute has no UPS line. wall times each minute of game ticks in real
-- time; ratio times Ratio's own on_tick work (every combinator, every surface).
local wall, ratio, ratio_ticks

function M.before()
  if ratio then ratio.restart() else ratio = helpers.create_profiler() end
end

function M.after()
  if ratio then ratio.stop(); ratio_ticks = (ratio_ticks or 0) + 1 end
end

local function wlog(s)
  helpers.write_file(WATCH_TXT, "[" .. string.format("%7.1f", (game.tick - storage.gleba_watch.start) / 3600) .. " min] " .. s .. "\n", true)
end

local function totals(stats)
  local t = {}
  for name, n in pairs(stats.input_counts) do t[name] = n end
  return t
end

local function egg_count(e)
  local ok, n = pcall(function() return e.get_item_count("pentapod-egg") end)
  if ok and type(n) == "number" and n > 0 then return n end
  if e.type == "inserter" then
    local ok2, h = pcall(function() return e.held_stack end)
    if ok2 and h and h.valid_for_read and h.name == "pentapod-egg" then return h.count end
  end
  if e.type == "transport-belt" or e.type == "underground-belt" or e.type == "splitter" then
    local sum = 0
    for i = 1, e.get_max_transport_line_index() do
      local ok3, c = pcall(function() return e.get_transport_line(i).get_item_count("pentapod-egg") end)
      if ok3 and type(c) == "number" then sum = sum + c end
    end
    return sum
  end
  return 0
end

function M.watch_start(player, minutes)
  local surface = game.surfaces["gleba"]
  if not surface then
    player.print("[Ratio] Gleba watch: no Gleba surface in this save.")
    return
  end
  local seen = {}
  local prof = helpers.create_profiler()
  local found = surface.find_entities_filtered({ name = WRIGGLERS })
  prof.stop()
  for _, e in pairs(found) do seen[e.unit_number] = true end
  storage.gleba_watch = {
    player = player.index, force = player.force.name, start = game.tick,
    stop = game.tick + minutes * 3600, seen = seen, minute = { kinds = {}, hatch = 0, attack = 0 },
    kills = totals(player.force.get_kill_count_statistics(surface)),
    losses = totals(game.forces.enemy.get_kill_count_statistics(surface)),
    next_minute = game.tick + 3600, hatch = 0, attack = 0, sites = {},
  }
  helpers.write_file(WATCH_TXT, "", false)
  wlog("Gleba watch for " .. minutes .. " min from tick " .. game.tick .. "; " .. table_size(seen) ..
    " premature wrigglers already on Gleba (ignored). 'hatch?' = eggs held within 8 tiles and no attacker within 40.")
  helpers.write_file(WATCH_TXT, { "", "One scan of Gleba for wrigglers (done once a second): ", prof, "\n" }, true)
  wlog("UPS = 3600 / (the minute's real duration in seconds); a pause or a save inflates that minute.")
  wall, ratio, ratio_ticks = helpers.create_profiler(), nil, 0
  player.print("[Ratio] Gleba watch: " .. minutes .. " min, read-only. Lines go to script-output/" .. WATCH_TXT ..
    " as they happen. /ratio-probe gleba stop ends it early.")
end

local function finish(reason)
  local w = storage.gleba_watch
  wlog("== End (" .. reason .. ") ==")
  wlog(string.format("new wrigglers: %d with eggs nearby and no attacker (hatch?), %d near attackers or with no eggs nearby",
    w.hatch, w.attack))
  local list = {}
  for k, n in pairs(w.sites) do list[#list + 1] = { k, n } end
  table.sort(list, function(a, b) return a[2] > b[2] end)
  if #list > 0 then wlog("hatch? sites (32-tile squares), most first:") end
  for i = 1, math.min(20, #list) do wlog(string.format("  %4d at %s", list[i][2], list[i][1])) end
  local player = game.get_player(w.player)
  storage.gleba_watch = nil
  if player then player.print("[Ratio] Gleba watch ended (" .. reason .. "). Results in script-output/" .. WATCH_TXT .. ".") end
end

function M.watch_stop(player)
  if storage.gleba_watch then finish("stopped") else player.print("[Ratio] No Gleba watch running.") end
end

function M.tick()
  local w = storage.gleba_watch
  if not w or game.tick % 60 ~= 0 then return end
  local surface = game.surfaces["gleba"]
  local force = game.forces[w.force]
  if not (surface and force) then storage.gleba_watch = nil; return end

  local found = surface.find_entities_filtered({ name = WRIGGLERS })
  local now = {}
  for _, e in pairs(found) do
    local u = e.unit_number
    now[u] = true
    if not w.seen[u] then
      local pos = e.position
      local eggs, holders = 0, {}
      for _, h in pairs(surface.find_entities_filtered({ position = pos, radius = 8, type = HOLDERS, force = force })) do
        local n = egg_count(h)
        if n > 0 then
          eggs = eggs + n
          if #holders < 3 then holders[#holders + 1] = h.name .. " " .. n end
        end
      end
      local attackers = surface.count_entities_filtered({ position = pos, radius = 40, name = ATTACKERS })
      local kind = e.name:match("^(%a+)")
      w.minute.kinds[kind] = (w.minute.kinds[kind] or 0) + 1
      local verdict
      if eggs > 0 and attackers == 0 then
        verdict = "hatch?"
        w.hatch = w.hatch + 1
        w.minute.hatch = w.minute.hatch + 1
        local key = string.format("[gps=%d,%d,gleba]", math.floor(pos.x / 32) * 32 + 16, math.floor(pos.y / 32) * 32 + 16)
        w.sites[key] = (w.sites[key] or 0) + 1
      else
        verdict = attackers > 0 and ("attack (" .. attackers .. " attackers within 40)") or "no eggs nearby"
        w.attack = w.attack + 1
        w.minute.attack = w.minute.attack + 1
      end
      wlog(string.format("%s %s [gps=%.1f,%.1f,gleba] eggs within 8: %d%s", verdict, e.name, pos.x, pos.y, eggs,
        #holders > 0 and (" (" .. table.concat(holders, ", ") .. ")") or ""))
    end
  end
  w.seen = now

  if game.tick >= w.next_minute then
    w.next_minute = w.next_minute + 3600
    local stats = force.get_item_production_statistics(surface)
    local function rate(cat)
      local t = 0
      for name in pairs(prototypes.quality) do
        local ok, v = pcall(stats.get_flow_count, { name = { name = "pentapod-egg", quality = name }, category = cat,
          precision_index = defines.flow_precision_index.one_minute })
        if ok and type(v) == "number" then t = t + v end
      end
      return t
    end
    local kills = totals(force.get_kill_count_statistics(surface))
    local killed = 0
    for name, n in pairs(kills) do
      if name:find("pentapod") then killed = killed + n - (w.kills[name] or 0) end
    end
    w.kills = kills
    local losses = totals(game.forces.enemy.get_kill_count_statistics(surface))
    local lost = {}
    for name, n in pairs(losses) do
      local d = n - (w.losses[name] or 0)
      if d > 0 and not name:find("pentapod") then lost[#lost + 1] = name .. " " .. d end
    end
    w.losses = losses
    local kinds = {}
    for k, n in pairs(w.minute.kinds) do kinds[#kinds + 1] = k .. " " .. n end
    wlog(string.format("MINUTE eggs made %.0f used %.0f /min | new wrigglers: %s (hatch? %d, other %d) | pentapods killed %d | enemy destroyed: %s",
      rate("input"), rate("output"), #kinds > 0 and table.concat(kinds, ", ") or "none", w.minute.hatch, w.minute.attack,
      killed, #lost > 0 and table.concat(lost, ", ") or "nothing"))
    w.minute = { kinds = {}, hatch = 0, attack = 0 }
    if wall then
      wall.stop()
      helpers.write_file(WATCH_TXT, { "", "  UPS: 3600 ticks took ", wall, "\n" }, true)
    end
    wall = helpers.create_profiler()
    if ratio and ratio_ticks and ratio_ticks > 0 then
      ratio.stop()
      ratio.divide(ratio_ticks)
      helpers.write_file(WATCH_TXT, { "", "  Ratio's script time per tick (average of ", tostring(ratio_ticks), " ticks): ", ratio, "\n" }, true)
    end
    ratio, ratio_ticks = nil, 0
  end

  if game.tick >= w.stop then finish("time up") end
end

return M
