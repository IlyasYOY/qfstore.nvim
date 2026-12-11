local t = require "test.testutil"
dofile "test/setup.lua"

local config = require "qfstore.config"
local health = require "qfstore.health"

local function capture_health()
    local reports = {}
    local captured = {}
    for _, level in ipairs { "start", "ok", "warn", "error", "info" } do
        captured[level] = function(message, advice)
            reports[#reports + 1] = {
                level = level,
                message = tostring(message),
                advice = advice,
            }
        end
    end
    return captured, reports
end

local function has_report(reports, level, text)
    for _, report in ipairs(reports) do
        if report.level == level and report.message:find(text, 1, true) then
            return true
        end
    end
    return false
end

t.describe("qfstore.health", function()
    local original_health

    t.before_each(function()
        original_health = vim.health
        config.setup {
            store_dir = vim.fs.joinpath(
                vim.fn.getcwd(),
                ".test-work",
                "health-store"
            ),
        }
    end)

    t.after_each(function()
        vim.health = original_health
        config.setup()
    end)

    t.it("reports commands, storage, and optional Oil support", function()
        local captured, reports = capture_health()
        vim.health = captured
        health.check()

        t.eq(true, has_report(reports, "start", "qfstore.nvim"))
        t.eq(true, has_report(reports, "ok", ":QfStore is registered"))
        t.eq(true, has_report(reports, "info", "created on first write"))
        t.eq(
            true,
            has_report(reports, "info", "browse commands will use :edit")
                or has_report(reports, "ok", "oil.nvim is available")
        )
    end)
end)
