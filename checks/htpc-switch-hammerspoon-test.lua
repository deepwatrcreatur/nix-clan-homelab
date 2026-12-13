-- Runs the generated Hammerspoon config against a stub `hs` and checks
-- what Ctrl+Alt+Tab does in each case (modules/_hm/workstation-desktop/htpc-switch.nix).
-- Usage: lua htpc-switch-hammerspoon-test.lua <init.lua>
local config = arg[1]
local failures = 0

local function run(front, youtubeRunning)
  local log = {}
  local function app(name)
    return {
      name = function() return name end,
      activate = function() log[#log + 1] = "activate " .. name end,
    }
  end
  hs = {
    -- Real hs.execute returns (output, status, type, rc).
    execute = function()
      if youtubeRunning then return "4242\n", true, "exit", 0 end
      return "", false, "exit", 1
    end,
    application = {
      frontmostApplication = function() return front and app(front) or nil end,
      applicationForPID = function(pid) return app("youtube-tv pid " .. pid) end,
      launchOrFocus = function(name) log[#log + 1] = "launchOrFocus " .. name end,
    },
    task = { new = function() return { start = function() log[#log + 1] = "launch youtube-tv" end } end },
    hotkey = { bind = function(_, _, fn) hs.pressed = fn end },
    pathwatcher = { new = function() return { start = function() end } end },
    reload = function() end,
  }
  dofile(config)
  local ok, err = pcall(hs.pressed)
  return ok and table.concat(log, "; ") or ("error: " .. tostring(err))
end

local function expect(label, got, want)
  if got ~= want then
    failures = failures + 1
    print("FAIL " .. label .. ": got [" .. got .. "], want [" .. want .. "]")
  else
    print("ok   " .. label)
  end
end

expect("Plex in front, YouTube TV running", run("Plex HTPC", true), "activate youtube-tv pid 4242")
expect("Plex in front, YouTube TV stopped", run("Plex HTPC", false), "launch youtube-tv")
expect("YouTube TV in front", run("Google Chrome", true), "launchOrFocus Plex HTPC")
expect("nothing in front", run(nil, false), "launchOrFocus Plex HTPC")
os.exit(failures == 0 and 0 or 1)
