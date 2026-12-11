local t = require "test.testutil"
dofile "test/setup.lua"

local qfstore = require "qfstore"

t.describe("qfstore storage", function()
    local project
    local original_cwd

    t.before_each(function()
        original_cwd = vim.fn.getcwd()
        project = vim.fs.joinpath(original_cwd, ".test-work", "storage-spec")
        vim.fn.delete(project, "rf")
        vim.fn.mkdir(project, "p")
        vim.cmd.cd(project)
        vim.fn.setqflist({}, "f")
        qfstore.setup { open_quickfix = false }
    end)

    t.after_each(function()
        pcall(vim.cmd, "silent! cclose")
        vim.fn.setqflist({}, "f")
        qfstore.setup()
        vim.cmd.cd(original_cwd)
        vim.fn.delete(project, "rf")
    end)

    t.it(
        "stores stable filenames and loads a new quickfix stack entry",
        function()
            local filename = vim.fs.joinpath(project, "src", "main.lua")
            vim.fn.setqflist({}, " ", {
                title = "before",
                items = {
                    {
                        filename = filename,
                        lnum = 3,
                        col = 2,
                        text = "failure",
                    },
                },
            })
            local previous_id = vim.fn.getqflist({ id = 0 }).id

            local ok, count = qfstore.store { name = "build" }
            t.eq(true, ok)
            t.eq(1, count)

            local path = vim.fs.joinpath(project, ".vim", "lists", "build.json")
            local payload =
                vim.json.decode(table.concat(vim.fn.readfile(path), "\n"))
            t.eq(filename, payload.items[1].filename)
            t.eq(nil, payload.items[1].bufnr)

            ok = qfstore.load { name = "build" }
            t.eq(true, ok)
            local restored = vim.fn.getqflist { id = 0, title = 1, items = 1 }
            t.neq(previous_id, restored.id)
            t.eq("before", restored.title)
            t.eq(filename, vim.api.nvim_buf_get_name(restored.items[1].bufnr))
        end
    )

    t.it("loads the existing persisted format without migration", function()
        local store = vim.fs.joinpath(project, ".vim", "lists")
        vim.fn.mkdir(store, "p")
        vim.fn.writefile(
            vim.fn.readfile(
                vim.fs.joinpath(
                    original_cwd,
                    "test",
                    "fixtures",
                    "existing-format.json"
                )
            ),
            vim.fs.joinpath(store, "existing-format.json")
        )

        local ok, err = qfstore.load { name = "existing-format" }
        t.eq(true, ok, err)
        local restored = vim.fn.getqflist { title = 1, items = 1 }
        t.eq("legacy compiler", restored.title)
        t.eq(1, #restored.items)
        t.eq(
            "/legacy/project/example.lua",
            vim.api.nvim_buf_get_name(restored.items[1].bufnr)
        )
    end)
end)
