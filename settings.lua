data:extend({
  {
    type = "bool-setting",
    name = "rsun-pollution-enabled",
    setting_type = "runtime-global",
    default_value = true,
    order = "p-a"
  },
  {
    type = "double-setting",
    name = "rsun-pollution-alpha",           -- strength of pollution attenuation
    setting_type = "runtime-global",
    default_value = 0.0015,                  -- exp(-alpha * pollution); 100 pollution -> ~0.86
    minimum_value = 0.0001,
    maximum_value = 0.01,
    order = "p-b"
  },
  {
    type = "double-setting",
    name = "rsun-pollution-min-factor",      -- floor so it never fully kills solar
    setting_type = "runtime-global",
    default_value = 0.50,                    -- 50% floor
    minimum_value = 0.10,
    maximum_value = 1.00,
    order = "p-c"
  },
  {
    type = "int-setting",
    name = "rsun-pollution-cache-ticks",     -- how often to refresh a chunk's pollution reading
    setting_type = "runtime-global",
    default_value = 300,                     -- 5 seconds @ 60 UPS
    minimum_value = 30,
    maximum_value = 3600,
    order = "p-d"
  }
})
