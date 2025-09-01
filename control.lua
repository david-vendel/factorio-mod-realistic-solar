-- Realistic Solar Graph — simple curve via surface.solar_power_multiplier
-- Factorio 2.0+ / Space Age ready

-- ==========================
-- Globals & config
-- ==========================
local function ensure_globals()
  if not global then rawset(_G, "global", {}) end
  global.const_by_surface = global.const_by_surface or {}  -- [surface_index] -> constants table
  global.cfg = global.cfg or {}
  if global.start_tick == nil then global.start_tick = 0 end
end

global.pollution_cache = global.pollution_cache or {}  -- key -> {v, tick}

-- pollution helpers
local function chunk_xy(pos)
  return math.floor(pos.x / 32), math.floor(pos.y / 32)
end

local function pollution_factor(surface, pos)
  local cfg = global.cfg
  if not cfg.pollution_enabled then return 1.0 end

  local cx, cy = chunk_xy(pos)
  local key = surface.index .. ":" .. cx .. ":" .. cy
  local entry = global.pollution_cache[key]
  local now = game.tick

  if not entry or (now - entry.tick) > (cfg.pollution_ttl or 300) then
    -- sample pollution at chunk center
    local center = {x = cx * 32 + 16, y = cy * 32 + 16}
    local p = surface.get_pollution(center) or 0

    -- attenuation: exp(-alpha * pollution), floored at pollution_min
    local alpha = cfg.pollution_alpha or 0.0015
    local f = math.exp(-alpha * p)
    local floorf = cfg.pollution_min or 0.5
    if f < floorf then f = floorf end

    entry = { v = f, tick = now }
    global.pollution_cache[key] = entry
  end

  return entry.v
end
-- pollution helpers

local function read_cfg()
  global.cfg.day_minutes = (settings.global["rsun-daylength-minutes"]
      and settings.global["rsun-daylength-minutes"].value) or 3

  global.cfg.night_frac = (settings.global["rsun-night-fraction"]
      and settings.global["rsun-night-fraction"].value) or 0.5

  global.cfg.steep = (settings.global["rsun-curve-steepness"]
      and settings.global["rsun-curve-steepness"].value) or 1.35

  global.cfg.max_cloud = (settings.global["rsun-max-cloudiness"]
      and settings.global["rsun-max-cloudiness"].value) or 0.0

  global.cfg.nominal_W = (settings.startup["rsun-solar-nominal-w"]
      and settings.startup["rsun-solar-nominal-w"].value) or 60000

  -- **new**: scaling factor
  global.cfg.scale = (settings.global["rsolar-solar-scaling-factor"]
      and settings.global["rsolar-solar-scaling-factor"].value) or 2.45

  if game and game.tick then
    global.start_tick = game.tick
    if game.print then
      game.print({"", "[RealisticSunshine] Updated config: day=", global.cfg.day_minutes,
        " min, scaling=", global.cfg.scale})
    end
  end

    global.cfg.pollution_enabled = (settings.global["rsun-pollution-enabled"]
    and settings.global["rsun-pollution-enabled"].value) or true

  global.cfg.pollution_alpha = (settings.global["rsun-pollution-alpha"]
    and settings.global["rsun-pollution-alpha"].value) or 0.0015

  global.cfg.pollution_min = (settings.global["rsun-pollution-min-factor"]
    and settings.global["rsun-pollution-min-factor"].value) or 0.50

  global.cfg.pollution_ttl = (settings.global["rsun-pollution-cache-ticks"]
    and settings.global["rsun-pollution-cache-ticks"].value) or 300

end


-- Map surface.daytime into [0,1] daylight phase between dawn (D) and dusk (E),
-- return nil if it's night (so we output 0).
local function daylight_phase(surface, c)
  local t = surface.daytime
  local D, E = c.D, c.E
  if D < E then
    if t <= D or t >= E then return nil end
    return (t - D) / (E - D)
  else
    -- daylight crosses midnight (rare with modded surfaces)
    if t >= D then return (t - D) / (1 - D + E)
    elseif t <= E then return (t + (1 - D)) / (1 - D + E)
    else return nil end
  end
end

-- Realistic clear-sky-like GHI shape (normalized):
-- Use Haurwitz-style: GHI ~ μ * exp(-k/μ), with μ ~ sin(pi * phase),
-- normalize so peak ≈ 1. Clamp tiny values to extend the "power night".
local function realistic_clear_sky_ratio(phase)
  -- solar elevation proxy (0..1)
  local mu = math.sin(math.pi * phase)          -- 0 at dawn/dusk, 1 at noon (proxy for cos(Z))
  if mu <= 0 then return 0 end
  -- Haurwitz-like extinction
  local k = 0.057                                -- canonical constant
  local ghi = mu * math.exp(-k / mu)
  local ghi_noon = math.exp(-k)                  -- when mu=1
  local r = ghi / ghi_noon                       -- normalize so noon ≈ 1
  -- Lower cut-in threshold for smoother sunrise ramp
  if r < 0.003 then return 0 end                 -- panels start producing at very low output
  -- Stronger gamma for more gradual ramp-up
  return r ^ 1.2
end



-- ==========================
-- Curve constants per surface
-- ==========================
local function compute_constants_for_surface(surface)
  -- Times in order: dusk (E), evening (n), morning (d), dawn (D)
  local E = surface.dusk
  local n = surface.evening
  local d = surface.morning
  local D = surface.dawn

  local pre_slope = -1.0 / (n - E)
  local post_slope =  1.0 / (D - d)
  local pre_mul  = math.pi / (2.0 * n)
  local post_mul = math.pi / (2.0 * (1.0 - d))

  -- Balance so average power matches vanilla area under curve
  local power_before = (2.0 + E + n - d - D) / 2.0
  local power_after  = 1.0 / pre_mul + 1.0 / post_mul
  local correction_mul = power_before / power_after

  global.const_by_surface[surface.index] = {
    E = E, n = n, d = d, D = D,
    pre_slope = pre_slope, post_slope = post_slope,
    pre_mul = pre_mul, post_mul = post_mul,
    correction_mul = correction_mul
  }
end

local function compute_constants_all()
  for _, surface in pairs(game.surfaces) do
    compute_constants_for_surface(surface)
  end
end

-- Cosine helper pieces
local function pre_curve(t, c)   return math.cos(t * c.pre_mul) end
local function post_curve(t, c)  return math.cos((1.0 - t) * c.post_mul) end

-- ==========================
-- Optional visual day driver (for fast debugging)
-- ==========================
local function drive_visual_day()
  if not global.cfg.enable_visual_day then return end
  local minutes = math.max(1, global.cfg.day_minutes or 3)
  local period = minutes * 60 * 60 -- ticks
  local frac = ((game.tick - (global.start_tick or 0)) % period) / period
  for _, surface in pairs(game.surfaces) do
    if surface.freeze_daytime ~= true then surface.freeze_daytime = true end
    surface.daytime = frac
  end
end

-- ==========================
-- Lifecycle
-- ==========================
script.on_init(function()
  ensure_globals()
  compute_constants_all()
  read_cfg()
end)

script.on_configuration_changed(function()
  ensure_globals()
  compute_constants_all()
  read_cfg()
end)

script.on_event(defines.events.on_runtime_mod_setting_changed, function(e)
  if not e or not e.setting then return end
  if e.setting:find("^rsun%-") then
    read_cfg()
  end
end)

-- When a new surface is created (Space Age), compute constants
script.on_event(defines.events.on_surface_created, function(e)
  ensure_globals()
  local s = game.get_surface(e.surface_index)
  if s then compute_constants_for_surface(s) end
end)

-- If surface properties change (rare), allow manual recompute (remote interface could be added later)

-- ==========================
-- Main loop — set solar_power_multiplier
-- ==========================
script.on_event(defines.events.on_tick, function()
  ensure_globals()
  drive_visual_day()

for _, surface in pairs(game.surfaces) do
  local c = global.const_by_surface[surface.index]
  if not c then
    compute_constants_for_surface(surface)
    c = global.const_by_surface[surface.index]
  end

  -- Get daylight phase in [0,1]; nil => night
  local ph = daylight_phase(surface, c)
  local mult
  if not ph then
    mult = 0
  else
    mult = realistic_clear_sky_ratio(ph)
  end

  -- Smooth, realistic solar: weak dawn/dusk, rounded noon.
  -- global.cfg.scale is so total energy generated per day remains same as in vanilla game.
surface.solar_power_multiplier = mult * (global.cfg.scale or 2.45)
end

end)
