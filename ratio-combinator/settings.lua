-- Map and per-player settings (spec 3.6).
data:extend({
  {
    type = "int-setting",
    name = "ratio-op-budget",
    setting_type = "runtime-global",
    default_value = 1000,
    minimum_value = 100,
    maximum_value = 10000,
    order = "a",
  },
  {
    type = "int-setting",
    name = "ratio-ops-warning",
    setting_type = "runtime-global",
    default_value = 50000,
    minimum_value = 1000,
    maximum_value = 1000000,
    order = "b",
  },
  {
    type = "bool-setting",
    name = "ratio-alt-text",
    setting_type = "runtime-per-user",
    default_value = true,
    order = "c",
  },
})
