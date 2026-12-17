-- /ratio-probe overgrowth: the game mechanics the overgrowth soil guide needs
-- (docs/todo.md, Guides). It builds, on Gleba, Nauvis and a new platform over
-- Gleba, and answers three questions:
--   1. Radar universe mode (2.1.7): does a signal on a Gleba radar reach a
--      radar on the same channel on a platform, and on Nauvis? How many ticks
--      does it take? Does a radar on another channel, or one in surface mode,
--      stay separate?
--   2. Does the platform's schedule interrupt fire on a signal that arrives
--      by radar (hub wired to the platform radar, send_to_platform on)?
--   3. Does a cargo landing pad set its requests from a wire (set_requests)?
-- Constant combinators drive the signals, so the probe tests the game, not
-- Ratio: a Ratio combinator only reads and writes wires.
-- Writes script-output/ratio-probe-overgrowth.txt.
-- TEST SAVES ONLY: it makes planet surfaces, a platform and a landing pad.
local M = {}

local LOG_FILE = "ratio-probe-overgrowth.txt"
local PLATFORM_NAME = "Ratio overgrowth probe"
local AT = { x = 300, y = -300 }        -- the site on Gleba and on Nauvis
local W = defines.wire_connector_id
local CHANNEL = { type = "virtual", name = "signal-X" }
local OTHER = { type = "virtual", name = "signal-Y" }
local F = { type = "virtual", name = "signal-F" }   -- "fetch eggs"
local S = { type = "virtual", name = "signal-S" }   -- on the surface-mode radar
local EGGS = { type = "item", name = "biter-egg", quality = "normal" }

local BASELINE = 300      -- ticks with F off before it goes on
local LATENCY = 120       -- ticks watched tick by tick after F goes on
local WATCH = 1800        -- ticks the schedule is watched after that, logged each second

local function add(t, s) t.lines[#t.lines + 1] = s end

local function try(f, ...)
  local ok, v = pcall(f, ...)
  if ok then return v end
  return "ERROR " .. tostring(v)
end

local function name_of(defs, v)
  for k, x in pairs(defs) do if x == v then return k end end
  return tostring(v)
end

local function keep(e)
  if e then
    storage.overgrowth_entities = storage.overgrowth_entities or {}
    table.insert(storage.overgrowth_entities, e)
  end
  return e
end

-- Clears and paves a site and returns a place(name, x, y) function.
local function site(t, label, s, tile, x0, y0, w, h)
  if tile ~= "space-platform-foundation" then
    s.request_to_generate_chunks({ x0, y0 }, 2)
    s.force_generate_chunk_requests()
    pcall(function() s.peaceful_mode = true end)
    for _, e in ipairs(s.find_entities_filtered({ area = { { x0 - 40, y0 - 40 }, { x0 + 40, y0 + 40 } }, force = "enemy" })) do
      e.destroy()
    end
  end
  local area = { { x0 - 1, y0 - 1 }, { x0 + w + 1, y0 + h + 1 } }
  for _, e in ipairs(s.find_entities_filtered({ area = area })) do
    if e.valid and e.type ~= "character" and e.type ~= "space-platform-hub" then e.destroy() end
  end
  local tiles = {}
  for x = x0 - 1, x0 + w do
    for y = y0 - 1, y0 + h do tiles[#tiles + 1] = { name = tile, position = { x, y } } end
  end
  s.set_tiles(tiles)
  return function(name, x, y)
    local e = s.create_entity({ name = name, position = { x0 + x, y0 + y }, force = game.forces.player })
    add(t, string.format("%s: %s %s", label, name, e and "placed" or "COULD NOT BE PLACED"))
    return keep(e)
  end
end

local function power(place, x, y)
  local eei = place("electric-energy-interface", x, y)
  if eei then
    pcall(function()
      eei.electric_buffer_size = 1e9
      eei.power_production = 1e8 / 60   -- 100 MW
      eei.power_usage = 0
      eei.energy = 1e9
    end)
  end
  place("substation", x + 3, y)
end

local function wire(a, b)
  local ok = try(function()
    return a.get_wire_connector(W.circuit_red, true).connect_to(b.get_wire_connector(W.circuit_red, true), false)
  end)
  return ok
end

local function set_cc(cc, sig, value)
  if not (cc and cc.valid) then return end
  local cb = cc.get_or_create_control_behavior()
  local sec = cb.get_section(1) or cb.add_section()
  local v = { type = sig.type, name = sig.name, quality = "normal" }
  if value then sec.set_slot(1, { value = v, min = value }) else sec.clear_slot(1) end
end

local function radar(t, place, x, y, mode, channel)
  local r = place("radar", x, y)
  if not r then return nil end
  add(t, "  set mode " .. mode .. ": " .. tostring(try(function()
    local cb = r.get_or_create_control_behavior()
    cb.mode = defines.control_behavior.radar.mode[mode]
    if channel then cb.universe_channel = channel end
    return string.format("mode %s, channel %s", name_of(defines.control_behavior.radar.mode, cb.mode),
      cb.universe_channel and cb.universe_channel.name or "none")
  end)))
  return r
end

local function signals(e)
  if not (e and e.valid) then return "gone" end
  return try(function()
    local net = e.get_circuit_network(W.circuit_red)
    if not net then return "no red network" end
    local parts = {}
    for _, s in ipairs(net.signals or {}) do parts[#parts + 1] = s.signal.name .. "=" .. s.count end
    return #parts > 0 and table.concat(parts, " ") or "(none)"
  end)
end

local function has(e, sig)
  local ok, v = pcall(function()
    local net = e.get_circuit_network(W.circuit_red)
    return net and net.get_signal(sig) or 0
  end)
  return ok and v ~= 0
end

local function pad_sections(t, label)
  local pad = t.pad
  if not (pad and pad.valid) then add(t, label .. " landing pad: none"); return end
  add(t, label .. " landing pad sections: " .. tostring(try(function()
    local ls = pad.get_logistic_sections()
    local parts = {}
    for i, sec in ipairs(ls.sections) do
      local fs = {}
      for _, f in ipairs(sec.filters) do
        if f.value then
          fs[#fs + 1] = string.format("%s min %s%s", f.value.name, tostring(f.min),
            f.import_from and (" from " .. (type(f.import_from) == "string" and f.import_from or f.import_from.name)) or "")
        end
      end
      parts[#parts + 1] = string.format("#%d type %s active %s [%s]", i, name_of(defines.logistic_section_type, sec.type),
        tostring(sec.active), table.concat(fs, ", "))
    end
    return #parts > 0 and table.concat(parts, "; ") or "(no sections)"
  end)))
end

local function platform_line(t, label)
  local p = t.platform
  if not (p and p.valid) then add(t, label .. " platform: gone"); return end
  add(t, label .. " platform: " .. tostring(try(function()
    local sch = p.get_schedule()
    local recs = {}
    for i, r in ipairs(sch.get_records() or {}) do
      recs[#recs + 1] = string.format("%d:%s%s", i, tostring(r.station), r.created_by_interrupt and "(interrupt)" or "")
    end
    return string.format("state %s, paused %s, at %s, connection %s, distance %.3f, current %s, records [%s], hub F %s",
      name_of(defines.space_platform_state, p.state), tostring(p.paused),
      p.space_location and p.space_location.name or "-", p.space_connection and p.space_connection.name or "-",
      p.distance or 0, tostring(sch.current), table.concat(recs, " "), tostring(has(p.hub, F)))
  end)))
end

local function clear_asteroids(t)
  local p = t.platform
  if not (p and p.valid) then return end
  pcall(function()
    for _, a in ipairs(p.surface.find_entities_filtered({ type = "asteroid" })) do a.destroy() end
  end)
end

local function build_gleba(t)
  local planet = game.planets.gleba
  local s = planet.surface or planet.create_surface()
  t.gleba = s
  add(t, "== Gleba (surface " .. s.name .. ")")
  local place = site(t, "gleba", s, "refined-concrete", AT.x, AT.y, 30, 16)
  power(place, 1, 1)
  t.cc_f = place("constant-combinator", 8.5, 1.5)
  t.radar_g = radar(t, place, 11.5, 2.5, "universe", CHANNEL)
  add(t, "  wire constant combinator (F) -> radar: " .. tostring(wire(t.cc_f, t.radar_g)))
  t.radar_y = radar(t, place, 16.5, 2.5, "universe", OTHER)
  t.cc_s = place("constant-combinator", 20.5, 1.5)
  t.radar_s = radar(t, place, 23.5, 2.5, "surface")
  add(t, "  wire constant combinator (S) -> surface-mode radar: " .. tostring(wire(t.cc_s, t.radar_s)))
  set_cc(t.cc_s, S, 1)
  -- The landing pad: only one is allowed per surface, so reuse one if there is one.
  local pads = s.find_entities_filtered({ name = "cargo-landing-pad", force = "player" })
  if #pads > 0 then
    t.pad = pads[1]
    add(t, "gleba: reusing the landing pad at " .. t.pad.position.x .. "," .. t.pad.position.y)
  else
    t.pad = place("cargo-landing-pad", 5, 11)
  end
  if t.pad then
    t.cc_pad = place("constant-combinator", 10.5, 11.5)
    add(t, "  wire constant combinator (eggs) -> landing pad: " .. tostring(wire(t.cc_pad, t.pad)))
    add(t, "  landing pad set_requests on: " .. tostring(try(function()
      local cb = t.pad.get_or_create_control_behavior()
      cb.set_requests = true
      return cb.set_requests
    end)))
  end
end

local function build_nauvis(t)
  local s = game.planets.nauvis.surface
  add(t, "== Nauvis")
  local place = site(t, "nauvis", s, "refined-concrete", AT.x, AT.y, 16, 6)
  power(place, 1, 1)
  t.radar_n = radar(t, place, 8.5, 2.5, "universe", CHANNEL)
end

local function build_platform(t, player)
  add(t, "== Platform over Gleba")
  local p = player.force.create_space_platform({ name = PLATFORM_NAME, planet = "gleba", starter_pack = "space-platform-starter-pack" })
  if not p then add(t, "platform: create_space_platform returned nil"); return end
  t.platform = p
  storage.overgrowth_platform = p
  local hub = p.apply_starter_pack(true)
  add(t, "platform: hub " .. tostring(hub ~= nil))
  if not hub then return end
  local hx, hy = math.floor(hub.position.x), math.floor(hub.position.y)
  local place = site(t, "platform", p.surface, "space-platform-foundation", hx - 8, hy + 4, 16, 6)
  power(place, 1, 1)
  t.radar_p = radar(t, place, 8.5, 2.5, "universe", CHANNEL)
  add(t, "  wire platform radar -> hub: " .. tostring(wire(t.radar_p, hub)))
  add(t, "  hub send_to_platform on, read_contents off: " .. tostring(try(function()
    local cb = hub.get_or_create_control_behavior()
    cb.send_to_platform = true
    cb.read_contents = false
    return cb.send_to_platform
  end)))
  add(t, "  schedule: " .. tostring(try(function()
    local sch = p.get_schedule()
    sch.clear_records()
    sch.clear_interrupts()
    sch.add_record({ station = "gleba", wait_conditions = { { type = "time", ticks = 120 } } })
    sch.add_interrupt({
      name = "Fetch eggs",
      conditions = { { type = "circuit", condition = { first_signal = F, comparator = ">", constant = 0 } } },
      targets = { { station = "nauvis", wait_conditions = { { type = "time", ticks = 300 } } } },
    })
    p.paused = false
    return "gleba (wait 2 s), interrupt 'Fetch eggs' when F > 0 -> nauvis; interrupts " .. tostring(sch.interrupt_count)
  end)))
end

function M.start(player)
  if storage.overgrowth_probe then
    player.print("[Ratio] The overgrowth probe is already running.")
    return
  end
  local t = { player_index = player.index, lines = {}, t0 = game.tick }
  add(t, "Ratio overgrowth probe, game tick " .. game.tick)
  for _, name in ipairs({ "gleba", "nauvis" }) do
    pcall(function() player.force.unlock_space_location(name) end)
  end
  local ok, err = pcall(build_gleba, t)
  if not ok then add(t, "gleba: build failed: " .. tostring(err)) end
  ok, err = pcall(build_nauvis, t)
  if not ok then add(t, "nauvis: build failed: " .. tostring(err)) end
  ok, err = pcall(build_platform, t, player)
  if not ok then add(t, "platform: build failed: " .. tostring(err)) end
  add(t, "")
  add(t, "== Baseline, F off")
  storage.overgrowth_probe = t
  t.phase = "baseline"
  t.next = game.tick + BASELINE
  player.print(string.format("[Ratio] Overgrowth probe running for about %d s. Keep the game unpaused.",
    math.ceil((BASELINE + LATENCY + WATCH) / 60)))
end

local function network_lines(t, label)
  add(t, label .. " gleba radar X: " .. signals(t.radar_g))
  add(t, label .. " gleba radar Y (other channel): " .. signals(t.radar_y))
  add(t, label .. " gleba radar, surface mode: " .. signals(t.radar_s))
  add(t, label .. " platform radar X: " .. signals(t.radar_p))
  add(t, label .. " nauvis radar X: " .. signals(t.radar_n))
end

local function finish(t)
  add(t, "")
  add(t, "== Summary")
  local function seen(k)
    return t.first[k] and (t.first[k] - t.f_on) .. " ticks after F went on" or "never"
  end
  add(t, "1. F reached the platform radar: " .. seen("platform") .. "; the Nauvis radar: " .. seen("nauvis")
    .. "; the radar on channel Y: " .. seen("other") .. "; the platform saw S (surface-mode radar on Gleba): " .. tostring(t.leak_s or false))
  add(t, "2. Interrupt record for nauvis appeared: " .. (t.interrupt_at and ((t.interrupt_at - t.f_on) .. " ticks after F went on") or "never")
    .. "; before F went on: " .. tostring(t.early_interrupt or false))
  add(t, "3. Landing pad requests from the wire: see the 'after' sections line above")
  local text = table.concat(t.lines, "\n")
  log("\n" .. text)
  local ok = pcall(function() helpers.write_file(LOG_FILE, text .. "\n", false) end)
  storage.overgrowth_probe = nil
  local player = game.get_player(t.player_index)
  if player then
    player.print("[Ratio] Overgrowth probe done: " .. (ok and ("script-output/" .. LOG_FILE) or "see factorio-current.log")
      .. ". /ratio-probe overgrowth clear removes what it built.")
  end
end

local function has_interrupt_record(t)
  local p = t.platform
  if not (p and p.valid) then return false end
  local ok, v = pcall(function()
    for _, r in ipairs(p.get_schedule().get_records() or {}) do
      if r.station == "nauvis" and r.created_by_interrupt then return true end
    end
    return p.space_connection ~= nil
  end)
  return ok and v
end

local function step(t)
  local now = game.tick
  if now % 60 == 0 then clear_asteroids(t) end

  if t.phase == "baseline" then
    if has_interrupt_record(t) then t.early_interrupt = true end
    if (now - t.t0) % 60 == 0 then platform_line(t, string.format("t=%ds", (now - t.t0) / 60)) end
    if now < t.next then return end
    network_lines(t, "before")
    pad_sections(t, "before")
    platform_line(t, "before")
    set_cc(t.cc_f, F, 1)
    set_cc(t.cc_pad, EGGS, 500)
    t.f_on = now
    t.first = {}
    add(t, "")
    add(t, "== F = 1 on the Gleba radar, biter-egg = 500 on the landing pad's wire (tick " .. now .. ")")
    t.phase = "latency"
    t.next = now + LATENCY
    return
  end

  if t.phase == "latency" or t.phase == "watch" then
    if not t.first.platform and t.radar_p and t.radar_p.valid and has(t.radar_p, F) then t.first.platform = now end
    if not t.first.nauvis and t.radar_n and t.radar_n.valid and has(t.radar_n, F) then t.first.nauvis = now end
    if not t.first.other and t.radar_y and t.radar_y.valid and has(t.radar_y, F) then t.first.other = now end
    if t.radar_p and t.radar_p.valid and has(t.radar_p, S) then t.leak_s = true end
    if not t.interrupt_at and has_interrupt_record(t) then t.interrupt_at = now end
  end

  if t.phase == "latency" then
    if now < t.next then return end
    network_lines(t, "after")
    pad_sections(t, "after")
    add(t, "")
    add(t, "== Platform schedule, each second")
    t.phase = "watch"
    t.next = now + WATCH
    return
  end

  if t.phase == "watch" then
    if (now - t.f_on) % 60 == 0 then platform_line(t, string.format("t=+%ds", (now - t.f_on) / 60)) end
    if now >= t.next then finish(t) end
  end
end

-- The tick hooks swallow errors, so the probe reports its own: it writes
-- what it has, with the error, and stops.
function M.tick()
  local t = storage.overgrowth_probe
  if not t then return end
  local ok, err = pcall(step, t)
  if ok then return end
  add(t, "")
  add(t, "ERROR in phase " .. tostring(t.phase) .. " at tick " .. game.tick .. ": " .. tostring(err))
  local text = table.concat(t.lines, "\n")
  log("\n" .. text)
  pcall(function() helpers.write_file(LOG_FILE, text .. "\n", false) end)
  storage.overgrowth_probe = nil
  local player = game.get_player(t.player_index)
  if player then player.print("[Ratio] Overgrowth probe stopped on an error: " .. tostring(err) .. " (script-output/" .. LOG_FILE .. ")") end
end

-- Removes the entities and the platform; planet surfaces made stay.
function M.clear(player)
  storage.overgrowth_probe = nil
  local n = 0
  for _, e in ipairs(storage.overgrowth_entities or {}) do
    if e.valid then e.destroy(); n = n + 1 end
  end
  storage.overgrowth_entities = nil
  local p = storage.overgrowth_platform
  if p and p.valid then pcall(function() p.destroy() end) end
  storage.overgrowth_platform = nil
  player.print("[Ratio] Removed " .. n .. " probe entities and the probe platform.")
end

return M
