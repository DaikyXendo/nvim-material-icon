-- Add missing icons from nvim-tree/nvim-web-devicons to the Material tables.
--
-- The Material set is the source of truth: existing entries are never touched.
-- Only keys that are absent from every Material table are appended, so the
-- result is a superset of both icon sets.
--
-- Usage (from the repo root):
--   lua scripts/merge_upstream_icons.lua
--   lua scripts/merge_upstream_icons.lua --base ~/.local/share/nvim/lazy/nvim-web-devicons
--   lua scripts/merge_upstream_icons.lua --check
--
-- Options:
--   --base PATH|URL   Local checkout or git URL of nvim-web-devicons.
--                     Default: clone nvim-tree/nvim-web-devicons (master).
--   --repo DIR        Repository root. Default: current working directory.
--   --ref REF         Git ref used when cloning. Default: master
--   --check           Do not write; exit 1 if anything would be added.
--   --keep-temp       Do not remove the temporary clone.

local SCRIPT = "scripts/merge_upstream_icons.lua"

-------------------------------------------------------------------------------
-- CLI
-------------------------------------------------------------------------------

local function fail(msg)
    io.stderr:write(SCRIPT .. ": " .. msg .. "\n")
    os.exit(1)
end

local function parse_args(argv)
    local opts = { repo = ".", base = nil, ref = "master", check = false, keep_temp = false }
    local i = 1

    local function value(flag)
        i = i + 1
        if argv[i] == nil then
            fail(flag .. " needs a value")
        end
        return argv[i]
    end

    while i <= #argv do
        local a = argv[i]
        if a == "--base" then
            opts.base = value(a)
        elseif a == "--repo" then
            opts.repo = value(a)
        elseif a == "--ref" then
            opts.ref = value(a)
        elseif a == "--check" then
            opts.check = true
        elseif a == "--keep-temp" then
            opts.keep_temp = true
        elseif a == "--help" or a == "-h" then
            print(([[
%s — append missing nvim-web-devicons icons to the Material tables.

  --base PATH|URL   nvim-web-devicons checkout (default: clone %s)
  --repo DIR        repository root (default: .)
  --ref REF         branch/tag to clone (default: master)
  --check           verify without writing (exit 1 when icons would be added)
  --keep-temp       keep the temporary clone
]]):format(SCRIPT, "nvim-tree/nvim-web-devicons"))
            os.exit(0)
        else
            fail("unknown option: " .. a)
        end
        i = i + 1
    end

    if not opts.base or opts.base == "" then
        opts.base = os.getenv("NVIM_WEB_DEVICONS_DIR")
    end
    return opts
end

-------------------------------------------------------------------------------
-- Helpers
-------------------------------------------------------------------------------

local function shquote(s)
    return "'" .. tostring(s):gsub("'", "'\\''") .. "'"
end

local function exists(path)
    local f = io.open(path, "r")
    if f then
        f:close()
        return true
    end
    return false
end

local function read_file(path)
    local f, err = io.open(path, "r")
    if not f then
        return nil, err
    end
    local data = f:read("*a")
    f:close()
    return data
end

local function write_file(path, data)
    local f, err = io.open(path, "w")
    if not f then
        return nil, err
    end
    f:write(data)
    f:close()
    return true
end

local function sorted_keys(tbl)
    local keys = {}
    for k in pairs(tbl) do
        keys[#keys + 1] = k
    end
    table.sort(keys)
    return keys
end

local function count(tbl)
    local n = 0
    for _ in pairs(tbl) do
        n = n + 1
    end
    return n
end

local function quote(s)
    s = tostring(s)
    s = s:gsub("\\", "\\\\"):gsub('"', '\\"')
    s = s:gsub("\n", "\\n"):gsub("\r", "\\r"):gsub("\t", "\\t")
    return '"' .. s .. '"'
end

local function load_table(path)
    if not exists(path) then
        fail("file not found: " .. path)
    end
    local chunk, err = loadfile(path)
    if not chunk then
        fail(("cannot load %s: %s"):format(path, tostring(err)))
    end
    local ok, data = pcall(chunk)
    if not ok or type(data) ~= "table" then
        fail(("invalid table in %s: %s"):format(path, tostring(data)))
    end
    return data
end

local function validate(key, entry)
    if type(entry) ~= "table" then
        fail(("entry %q is not a table"):format(tostring(key)))
    end
    if type(entry.icon) ~= "string" or entry.icon == "" then
        fail(("entry %q has no icon"):format(tostring(key)))
    end
    if type(entry.color) ~= "string" or not entry.color:match("^#%x%x%x%x%x%x$") then
        fail(("entry %q has an invalid color: %s"):format(tostring(key), tostring(entry.color)))
    end
    if entry.name == nil then
        fail(("entry %q has no name"):format(tostring(key)))
    end
end

-------------------------------------------------------------------------------
-- Base resolution
-------------------------------------------------------------------------------

local function looks_like_url(s)
    return s:match("^[%w+.-]+://") ~= nil or s:match("^git@") ~= nil
end

local function resolve_base(opts)
    local base = opts.base
    if base and not looks_like_url(base) then
        if not exists(base) then
            fail("base directory not found: " .. base)
        end
        return base, nil
    end

    local url = base or "https://github.com/nvim-tree/nvim-web-devicons.git"
    local tmp = string.format(
        "%s/nvim-material-icon-upstream-%d-%d",
        os.getenv("TMPDIR") or "/tmp",
        os.time(),
        math.random(1000, 9999)
    )
    local cmd = string.format(
        "git clone --depth 1 --branch %s %s %s >/dev/null 2>&1",
        shquote(opts.ref),
        shquote(url),
        shquote(tmp)
    )
    local ok = os.execute(cmd)
    if ok ~= true and ok ~= 0 then
        fail("could not clone " .. url .. " (ref " .. opts.ref .. ")")
    end
    return tmp, tmp
end

local function icons_root(base)
    for _, dir in ipairs({ base .. "/lua/nvim-web-devicons", base .. "/nvim-web-devicons", base }) do
        if exists(dir .. "/default/icons_by_filename.lua") then
            return dir
        end
    end
    fail("could not find lua/nvim-web-devicons/default in " .. base)
end

-------------------------------------------------------------------------------
-- Rendering / insertion
-------------------------------------------------------------------------------

local function entry_text(key, e)
    return string.format(
        '\t[%s] = {\n\t\ticon = %s,\n\t\tcolor = %s,\n\t\tcterm_color = %s,\n\t\tname = %s,\n\t},\n',
        quote(key),
        quote(e.icon),
        quote(e.color),
        quote(e.cterm_color or ""),
        quote(e.name)
    )
end

local function insert_before_closing_brace(content, block)
    if block == "" then
        return content
    end
    local pos = content:match(".*()\n}")
    if not pos then
        fail("could not find the closing brace of the table")
    end
    return content:sub(1, pos) .. block .. "}\n"
end

local function filetype_text(key, value)
    return string.format('    [%s] = %s,\n', quote(key), quote(value))
end

-------------------------------------------------------------------------------
-- Main
-------------------------------------------------------------------------------

if math.randomseed then
    math.randomseed(os.time() + math.floor((os.clock() or 0) * 1000))
end

local opts = parse_args(arg or {})
local repo = opts.repo:gsub("/+$", "")
local base_path, temp_dir = resolve_base(opts)
local base_icons = icons_root(base_path)

local categories = {
    { field = "icons_by_filename", file = "icons_by_filename.lua", lowercase = true },
    { field = "icons_by_file_extension", file = "icons_by_file_extension.lua" },
    { field = "icons_by_operating_system", file = "icons_by_operating_system.lua" },
    { field = "icons_by_desktop_environment", file = "icons_by_desktop_environment.lua" },
    { field = "icons_by_window_manager", file = "icons_by_window_manager.lua" },
}

local function lua_path(theme, file)
    return repo .. "/lua/nvim-web-devicons/" .. theme .. "/" .. file
end

-- Keys already provided by the Material set, across every category. Filename
-- keys are compared lowercase because nvim-web-devicons does that at runtime.
local existing = {}
local existing_ft = {}

local current = {}
for _, category in ipairs(categories) do
    local tbl = load_table(lua_path("default", category.file))
    current[category.field] = tbl
    for key in pairs(tbl) do
        existing[category.lowercase and key:lower() or key] = true
    end
end

local filetypes = load_table(repo .. "/lua/nvim-web-devicons/filetypes.lua")
for ft in pairs(filetypes) do
    existing_ft[ft] = true
end

print(("base : %s"):format(base_icons))
print(("repo : %s"):format(repo))

local pending = {}

for _, category in ipairs(categories) do
    local base = load_table(base_icons .. "/default/" .. category.file)
    local light = load_table(base_icons .. "/light/" .. category.file)
    local new_keys = {}

    for _, key in ipairs(sorted_keys(base)) do
        validate(key, base[key])
        local compare = category.lowercase and key:lower() or key
        -- Compare case-insensitively even for extensions: `R` and `r` should not
        -- produce two entries, and Material wins over the upstream spelling.
        if not existing[compare] and not existing[compare:lower()] then
            new_keys[#new_keys + 1] = key
            existing[compare] = true
            existing[compare:lower()] = true
        end
    end

    if #new_keys > 0 then
        local block = {}
        local light_block = {}
        for _, key in ipairs(new_keys) do
            local out_key = category.lowercase and key:lower() or key
            block[#block + 1] = entry_text(out_key, base[key])
            light_block[#light_block + 1] = entry_text(out_key, light[key] or base[key])
        end
        pending[lua_path("default", category.file)] = table.concat(block)
        pending[lua_path("light", category.file)] = table.concat(light_block)
        print(("  %-32s +%d"):format(category.file, #new_keys))
    else
        print(("  %-32s +0"):format(category.file))
    end
end

-- filetypes: current mappings win; append upstream ones whose icon exists.
local base_filetypes = load_table(base_icons .. "/filetypes.lua")
local new_filetypes = 0
local ft_block = {}
for _, ft in ipairs(sorted_keys(base_filetypes)) do
    local icon_key = base_filetypes[ft]
    if
        not existing_ft[ft]
        and not icon_key:match("%$$")
        and (existing[icon_key] or existing[icon_key:lower()])
    then
        ft_block[#ft_block + 1] = filetype_text(ft, icon_key)
        existing_ft[ft] = true
        new_filetypes = new_filetypes + 1
    end
end
if new_filetypes > 0 then
    pending[repo .. "/lua/nvim-web-devicons/filetypes.lua"] = table.concat(ft_block)
end
print(("  %-32s +%d"):format("filetypes.lua", new_filetypes))

local changed = {}
for path, block in pairs(pending) do
    local data = read_file(path)
    if not data then
        fail("cannot read " .. path)
    end
    local updated = insert_before_closing_brace(data, block)
    if updated ~= data then
        changed[#changed + 1] = path
        if not opts.check then
            local ok, err = write_file(path, updated)
            if not ok then
                fail(("cannot write %s: %s"):format(path, tostring(err)))
            end
        end
    end
end
table.sort(changed)

if temp_dir and not opts.keep_temp then
    os.execute("rm -rf " .. shquote(temp_dir))
end

if opts.check then
    if #changed > 0 then
        print(("stale: icons would be added to %d file(s)"):format(#changed))
        for _, path in ipairs(changed) do
            print("  " .. path)
        end
        os.exit(1)
    end
    print("up to date")
    return
end

if #changed == 0 then
    print("no changes")
else
    print(("updated %d file(s)"):format(#changed))
    for _, path in ipairs(changed) do
        print("  " .. path)
    end
end
