local t = require "test.testutil"
dofile "test/setup.lua"

local qfstore = require "qfstore"

local case_number = 0

local function contains(haystack, needle)
    t.matches(needle, tostring(haystack), true)
end

local function repo_root(path)
    local source = debug.getinfo(1, "S").source:sub(2)
    local root = vim.fn.fnamemodify(source, ":p:h:h")
    if not path then
        return root
    end
    return vim.fs.joinpath(root, path)
end

local function store_path(name)
    return vim.fs.joinpath(vim.fn.getcwd(), ".vim", "lists", name .. ".json")
end

local function read_payload(name)
    local lines = vim.fn.readfile(store_path(name))
    return vim.json.decode(table.concat(lines, "\n"))
end

local function read_stored_text(name)
    return table.concat(vim.fn.readfile(store_path(name)), "\n")
end

local function set_qflist(title, items)
    vim.fn.setqflist({}, " ", { title = title, items = items })
end

local function with_project(run)
    case_number = case_number + 1
    local project =
        vim.fs.joinpath(vim.env.QFSTORE_TEST_WORK, "case-" .. case_number)
    local original_cwd = vim.fn.getcwd()
    local original_win = vim.api.nvim_get_current_win()
    local original_notify = vim.notify
    local original_select = vim.ui.select
    local original_date = os.date
    local original_oil = package.loaded.oil
    local original_preload_oil = package.preload.oil

    vim.fn.delete(project, "rf")
    vim.fn.mkdir(project, "p")
    vim.cmd.cd(project)
    vim.fn.setqflist({}, "f")
    pcall(vim.fn.setloclist, 0, {}, "f")
    vim.notify = function() end
    qfstore.setup()

    local ok, err = xpcall(function()
        run(project)
    end, debug.traceback)

    pcall(vim.cmd, "silent! cclose")
    pcall(vim.cmd, "silent! lclose")
    if vim.api.nvim_win_is_valid(original_win) then
        vim.api.nvim_set_current_win(original_win)
    end
    vim.fn.setqflist({}, "f")
    pcall(vim.fn.setloclist, 0, {}, "f")
    vim.notify = original_notify
    vim.ui.select = original_select
    os.date = original_date
    package.loaded.oil = original_oil
    package.preload.oil = original_preload_oil
    qfstore.setup()
    vim.cmd.cd(original_cwd)
    vim.fn.delete(project, "rf")

    if not ok then
        error(err, 0)
    end
end

t.it("registers every public command", function()
    for _, command in ipairs {
        "QfStore",
        "QfLoad",
        "QfRemove",
        "QfBrowseStore",
        "LlStore",
        "LlLoad",
        "LlRemove",
        "LlBrowseStore",
    } do
        t.eq(2, vim.fn.exists(":" .. command), command .. " is missing")
    end
end)

t.it("completes stored names for parameterized commands", function()
    with_project(function()
        local commands = { "QfStore", "QfLoad", "LlStore", "LlLoad" }
        local function complete(command, prefix)
            return vim.fn.getcompletion(command .. " " .. prefix, "cmdline")
        end

        for _, command in ipairs(commands) do
            t.eq({}, complete(command, ""))
        end

        for _, name in ipairs { "alpha", "alpha beta", "Beta", "literal[one]" } do
            set_qflist(name, {
                { filename = name .. ".lua", lnum = 1, text = name },
            })
            assert(qfstore.store { name = name })
        end

        local all_names = vim.tbl_map(function(entry)
            return entry.name
        end, qfstore.list())
        local alpha_names = vim.tbl_filter(function(name)
            return vim.startswith(name, "alpha")
        end, all_names)

        for _, command in ipairs(commands) do
            t.eq(all_names, complete(command, ""))
            t.eq(alpha_names, complete(command, "alpha"))
            t.eq({ "literal[one]" }, complete(command, "literal["))
            t.eq({}, complete(command, "missing"))
        end
    end)
end)

t.it("configures relative, absolute, and callback store directories", function()
    with_project(function(project)
        local function store_in(dir, name)
            set_qflist(name, {
                { filename = name .. ".lua", lnum = 1, text = name },
            })
            assert(qfstore.store { name = name })
            assert(
                vim.fn.filereadable(vim.fs.joinpath(dir, name .. ".json")) == 1
            )
        end

        local relative_dir = vim.fs.joinpath(project, ".qfstore")
        qfstore.setup { store_dir = ".qfstore" }
        store_in(relative_dir, "relative")
        t.eq(relative_dir, qfstore.list()[1].path:match "^(.*)/relative.json$")
        assert(qfstore.exists "relative")

        vim.fn.setqflist({}, "r", { items = {} })
        assert(qfstore.load { name = "relative" })
        t.eq("relative", vim.fn.getqflist()[1].text)
        vim.cmd "silent! cclose"

        local oil_path
        package.loaded.oil = {
            open = function(path)
                oil_path = path
            end,
        }
        qfstore.open_store()
        t.eq(relative_dir, oil_path)
        assert(qfstore.remove "relative")
        t.eq(false, qfstore.exists "relative")

        local absolute_dir = vim.fs.joinpath(project, "absolute-store")
        qfstore.setup { store_dir = absolute_dir }
        store_in(absolute_dir, "absolute")

        local callback_cwd
        local callback_dir = vim.fs.joinpath(project, "callback-store")
        qfstore.setup {
            store_dir = function(cwd)
                callback_cwd = cwd
                return "callback-store"
            end,
        }
        store_in(callback_dir, "callback")
        t.eq(project, callback_cwd)
    end)
end)

t.it("uses configured default names in the Lua API and commands", function()
    with_project(function()
        set_qflist("lua", {
            { filename = "lua.lua", lnum = 1, text = "lua" },
        })
        qfstore.setup {
            default_name = function()
                return "lua-default"
            end,
        }
        assert(qfstore.store())
        assert(qfstore.exists "lua-default")

        set_qflist("command", {
            { filename = "command.lua", lnum = 1, text = "command" },
        })
        qfstore.setup {
            default_name = function()
                return "command-default"
            end,
        }
        vim.cmd "QfStore"
        assert(qfstore.exists "command-default")
    end)
end)

t.it("formats stored JSON with the configured indentation", function()
    with_project(function()
        local special = 'formatted "value", [x] \\ path'
        set_qflist(special, {
            { filename = "formatted.lua", lnum = 1, text = special },
        })

        assert(qfstore.store { name = "compact" })
        t.eq(false, read_stored_text("compact"):find("\n", 1, true) ~= nil)

        qfstore.setup { json = { indent = true } }
        assert(qfstore.store { name = "default-indent" })
        contains(read_stored_text "default-indent", '\n  "title":')

        qfstore.setup {
            json = {
                indent = true,
                indent_size = 4,
            },
        }

        assert(qfstore.store { name = "formatted" })
        local text = read_stored_text "formatted"
        contains(text, '\n    "title":')
        contains(text, '\n        {\n            "')
        local decoded = vim.json.decode(text)
        t.eq(special, decoded.title)
        t.eq(special, decoded.items[1].text)
    end)
end)

t.it("passes slash escaping through to Neovim's JSON serializer", function()
    with_project(function()
        set_qflist("https://example.com", {
            { filename = "slash.lua", lnum = 1, text = "https://example.com" },
        })
        qfstore.setup { json = { escape_slash = true } }

        assert(qfstore.store { name = "escaped" })
        contains(read_stored_text "escaped", "https:\\/\\/example.com")
    end)
end)

t.it("can leave the quickfix window closed after loading", function()
    with_project(function()
        set_qflist("closed", {
            { filename = "closed.lua", lnum = 1, text = "closed" },
        })
        assert(qfstore.store { name = "closed" })
        vim.fn.setqflist({}, "r", { items = {} })

        qfstore.setup { open_quickfix = false }
        assert(qfstore.load { name = "closed" })
        t.eq(0, vim.fn.getqflist({ winid = 1 }).winid)
        t.eq("closed", vim.fn.getqflist()[1].text)
    end)
end)

t.it("resets omitted setup options to their defaults", function()
    with_project(function(project)
        qfstore.setup {
            store_dir = ".custom-store",
            open_quickfix = false,
            json = { indent = true },
        }
        qfstore.setup()
        set_qflist("reset", {
            { filename = "reset.lua", lnum = 1, text = "reset" },
        })
        assert(qfstore.store { name = "reset" })
        t.eq(false, read_stored_text("reset"):find("\n", 1, true) ~= nil)
        assert(
            vim.fn.filereadable(
                vim.fs.joinpath(project, ".vim", "lists", "reset.json")
            ) == 1
        )

        vim.fn.setqflist({}, "r", { items = {} })
        assert(qfstore.load { name = "reset" })
        assert(vim.fn.getqflist({ winid = 1 }).winid ~= 0)
    end)
end)

t.it("rejects invalid setup options and callback results", function()
    with_project(function()
        local function rejects(opts, message)
            local ok, err = pcall(qfstore.setup, opts)
            t.eq(false, ok)
            contains(err, message)
        end

        rejects("invalid", "setup options must be a table")
        rejects(false, "setup options must be a table")
        rejects({ unknown = true }, "unknown setup option 'unknown'")
        rejects({ store_dir = 1 }, "invalid value for setup option 'store_dir'")
        rejects(
            { default_name = "name" },
            "invalid value for setup option 'default_name'"
        )
        rejects(
            { open_quickfix = "yes" },
            "invalid value for setup option 'open_quickfix'"
        )
        rejects({ json = true }, "invalid value for setup option 'json'")
        rejects(
            { json = { indent = "yes" } },
            "invalid value for setup option 'json'"
        )
        rejects(
            { json = { indent_size = 0 } },
            "invalid value for setup option 'json'"
        )
        rejects(
            { json = { escape_slash = "yes" } },
            "invalid value for setup option 'json'"
        )
        rejects(
            { json = { unknown = true } },
            "invalid value for setup option 'json'"
        )

        qfstore.setup {
            store_dir = function()
                return nil
            end,
        }
        local ok, err = pcall(qfstore.list)
        t.eq(false, ok)
        contains(err, "store_dir must resolve to a non-empty string")

        qfstore.setup {
            default_name = function()
                return ""
            end,
        }
        set_qflist("invalid name", {
            { filename = "invalid.lua", lnum = 1, text = "invalid" },
        })
        ok, err = pcall(qfstore.store)
        t.eq(false, ok)
        contains(err, "default_name must return a non-empty string")

        qfstore.setup {
            store_dir = function()
                error("callback problem", 0)
            end,
        }
        ok, err = pcall(qfstore.list)
        t.eq(false, ok)
        contains(err, "store_dir callback failed: callback problem")
    end)
end)

t.it("stores and restores a quickfix list with stable filenames", function()
    with_project(function(project)
        local filename = vim.fs.joinpath(project, "example.lua")
        vim.fn.writefile({ "one", "two" }, filename)
        local bufnr = vim.fn.bufadd(filename)
        vim.fn.bufload(bufnr)
        set_qflist("compiler", {
            {
                bufnr = bufnr,
                lnum = 2,
                col = 3,
                end_lnum = 2,
                end_col = 6,
                text = "boom",
                type = "E",
                valid = 1,
            },
        })

        local ok, count = qfstore.store { name = "build" }
        assert(ok)
        t.eq(1, count)

        local payload = read_payload "build"
        t.eq("compiler", payload.title)
        t.eq(false, payload.loclist)
        t.eq(project, payload.cwd)
        t.eq(filename, payload.items[1].filename)
        t.eq(6, payload.items[1].end_col)

        local last_before = vim.fn.getqflist({ nr = "$" }).nr
        vim.fn.setqflist({}, "r", { items = {} })
        local load_ok, load_err = qfstore.load { name = "build" }
        assert(load_ok, load_err)
        t.eq(last_before + 1, vim.fn.getqflist({ nr = "$" }).nr)
        t.eq("compiler", vim.fn.getqflist({ title = 1 }).title)
        local items = vim.fn.getqflist()
        t.eq("boom", items[1].text)
        t.eq(2, items[1].lnum)
        assert(
            vim.fn.getwininfo(vim.fn.getqflist({ winid = 1 }).winid)[1].quickfix
        )
    end)
end)

t.it("stores and restores a location list", function()
    with_project(function(project)
        local winid = vim.api.nvim_get_current_win()
        local filename = vim.fs.joinpath(project, "location.lua")
        vim.fn.writefile({ "location" }, filename)
        vim.fn.setloclist(winid, {}, " ", {
            title = "locations",
            items = {
                {
                    filename = filename,
                    lnum = 1,
                    col = 1,
                    text = "location item",
                    valid = 1,
                },
            },
        })

        local ok, count = qfstore.store {
            name = "locations",
            loclist = true,
            winid = winid,
        }
        assert(ok)
        t.eq(1, count)
        vim.fn.setloclist(winid, {}, "r", { items = {} })

        local load_ok, load_err = qfstore.load {
            name = "locations",
            winid = winid,
        }
        assert(load_ok, load_err)
        t.eq("locations", vim.fn.getloclist(winid, { title = 1 }).title)
        t.eq("location item", vim.fn.getloclist(winid)[1].text)
        t.eq(0, vim.fn.getqflist({ winid = 1 }).winid)
    end)
end)

t.it("uses the timestamp default name", function()
    with_project(function()
        set_qflist("default", {
            { filename = "default.lua", lnum = 1, text = "default" },
        })
        os.date = function(format)
            if format == "%Y%m%d-%H%M%S" then
                return "20260709-123456"
            end
            return "2026-07-09 12:34:56"
        end

        local ok = qfstore.store()
        assert(ok)
        assert(qfstore.exists "20260709-123456")
        t.eq("2026-07-09 12:34:56", read_payload("20260709-123456").saved_at)
    end)
end)

t.it("lists entries newest first with metadata", function()
    with_project(function()
        set_qflist("older title", {
            { filename = "one.lua", lnum = 1, text = "one" },
        })
        assert(qfstore.store { name = "older" })
        set_qflist("newer title", {
            { filename = "two.lua", lnum = 2, text = "two" },
            { filename = "three.lua", lnum = 3, text = "three" },
        })
        assert(qfstore.store { name = "newer" })
        assert(vim.uv.fs_utime(store_path "older", 100, 100))
        assert(vim.uv.fs_utime(store_path "newer", 200, 200))

        local entries = qfstore.list()
        t.eq(2, #entries)
        t.eq("newer", entries[1].name)
        t.eq("newer title", entries[1].title)
        t.eq(2, entries[1].item_count)
        t.eq(false, entries[1].loclist)
        t.eq("older", entries[2].name)
    end)
end)

t.it("loads the existing dotfiles JSON format without migration", function()
    with_project(function()
        local dir = vim.fs.dirname(store_path "existing")
        vim.fn.mkdir(dir, "p")
        vim.fn.writefile(
            vim.fn.readfile(repo_root "test/fixtures/existing-format.json"),
            store_path "existing"
        )

        local ok, err = qfstore.load { name = "existing" }
        assert(ok, err)
        t.eq("legacy compiler", vim.fn.getqflist({ title = 1 }).title)
        local items = vim.fn.getqflist()
        t.eq("legacy error", items[1].text)
        t.eq(12, items[1].lnum)
    end)
end)

t.it("reports empty, missing, and malformed entries", function()
    with_project(function()
        local ok, err = qfstore.store { name = "empty" }
        t.eq(false, ok)
        t.eq("list is empty", err)

        ok, err = qfstore.load { name = "" }
        t.eq(false, ok)
        t.eq("name is required", err)

        ok, err = qfstore.load { name = "missing" }
        t.eq(false, ok)
        t.eq("no stored entry named 'missing'", err)

        local dir = vim.fs.dirname(store_path "bad")
        vim.fn.mkdir(dir, "p")
        vim.fn.writefile({ "{bad json" }, store_path "bad")
        ok, err = qfstore.load { name = "bad" }
        t.eq(false, ok)
        contains(err, "failed to parse")

        local entries = qfstore.list()
        t.eq(1, #entries)
        t.eq("bad", entries[1].name)
        t.eq(0, entries[1].item_count)
    end)
end)

t.it("removes stored entries and rejects missing entries", function()
    with_project(function()
        set_qflist("remove", {
            { filename = "remove.lua", lnum = 1, text = "remove" },
        })
        assert(qfstore.store { name = "remove" })
        assert(qfstore.exists "remove")
        assert(qfstore.remove "remove")
        t.eq(false, qfstore.exists "remove")
        local ok, err = qfstore.remove "remove"
        t.eq(false, ok)
        t.eq("no stored entry named 'remove'", err)
    end)
end)

t.it("notifies and returns nil when the picker is empty", function()
    with_project(function()
        local notification
        local level
        local choice = "unset"
        vim.notify = function(message, message_level)
            notification = message
            level = message_level
        end

        qfstore.pick_entry(function(entry)
            choice = entry
        end)

        t.eq(nil, choice)
        t.eq("qfstore: no stored entries", notification)
        t.eq(vim.log.levels.WARN, level)
    end)
end)

t.it("uses oil when available and falls back to edit", function()
    with_project(function()
        local oil_path
        package.loaded.oil = {
            open = function(path)
                oil_path = path
            end,
        }
        qfstore.open_store()
        t.eq(vim.fs.joinpath(vim.fn.getcwd(), ".vim", "lists"), oil_path)

        package.loaded.oil = nil
        package.preload.oil = function()
            error "oil unavailable"
        end
        local original_cmd = vim.cmd
        local command
        vim.cmd = function(value)
            command = value
        end
        qfstore.open_store()
        vim.cmd = original_cmd
        contains(command, "edit ")
        contains(command, ".vim/lists")
    end)
end)

t.it("preserves command overwrite and cancellation behavior", function()
    with_project(function()
        local notifications = {}
        vim.notify = function(message)
            notifications[#notifications + 1] = message
        end
        set_qflist("old", {
            { filename = "old.lua", lnum = 1, text = "old" },
        })
        vim.cmd "QfStore collision"

        set_qflist("new", {
            { filename = "new.lua", lnum = 2, text = "new" },
        })
        vim.ui.select = function(items, _, on_choice)
            on_choice(items[2])
        end
        vim.cmd "QfStore collision"
        t.eq("old", read_payload("collision").title)
        t.eq("qfstore: store cancelled", notifications[#notifications])

        vim.ui.select = function(items, _, on_choice)
            on_choice(items[1])
        end
        vim.cmd "QfStore collision"
        t.eq("new", read_payload("collision").title)
    end)
end)

t.it("loads and removes entries through command pickers", function()
    with_project(function()
        set_qflist("picked", {
            { filename = "picked.lua", lnum = 7, text = "picked item" },
        })
        assert(qfstore.store { name = "picked" })
        vim.fn.setqflist({}, "r", { items = {} })

        local prompts = {}
        vim.ui.select = function(items, opts, on_choice)
            prompts[#prompts + 1] = opts.prompt
            on_choice(items[1])
        end
        vim.cmd "QfLoad"
        t.eq("picked item", vim.fn.getqflist()[1].text)
        t.eq("Load quickfix entry:", prompts[1])
        vim.cmd "silent! cclose"

        vim.cmd "QfRemove"
        t.eq("Remove quickfix entry:", prompts[2])
        t.eq(false, qfstore.exists "picked")
    end)
end)
