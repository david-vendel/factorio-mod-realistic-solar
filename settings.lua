data:extend({
  {
    type = "double-setting",
    name = "rsolar-solar-scaling-factor",
    setting_type = "runtime-global",
    default_value = 2.45, -- in Vanilla, one solar panel charges 18MJ to batteries
    minimum_value = 0.5,
    maximum_value = 10.0,
    order = "z"
  }
})
