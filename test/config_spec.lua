local t = require "test.testutil"
dofile "test/setup.lua"

local function expect_error(callback, expected)
    local ok, err = pcall(callback)
    t.eq(false, ok)
    t.matches(expected, tostring(err), true)
end

local config = require "qfstore.config"

t.describe("qfstore.config", function()
    t.before_each(function()
        config.setup()
    end)

    t.after_each(function()
        config.setup()
    end)

    t.it("resets omitted options to defaults", function()
        config.setup {
            store_dir = ".custom",
            open_quickfix = false,
        }
        t.eq(false, config.open_quickfix())
        assert(config.store_dir():find(".custom", 1, true))

        config.setup()
        t.eq(true, config.open_quickfix())
        assert(config.store_dir():find(".vim/lists", 1, true))
    end)

    t.it("validates options and callback results", function()
        expect_error(function()
            config.setup { unknown = true }
        end, "unknown setup option")
        expect_error(function()
            config.setup { open_quickfix = "yes" }
        end, "invalid value")

        config.setup {
            store_dir = function()
                return ""
            end,
        }
        expect_error(config.store_dir, "non-empty string")
    end)
end)
