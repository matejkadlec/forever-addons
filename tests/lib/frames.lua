-- A client with frames (FRV-567): C_Timer.After(0) runs in the next one, GetTime() stands still within one, and the
-- profiling clock moves by what the work costs. Used by the tests of how much work a frame gets (framebudget_test.lua)
-- and of the requests that come while a pass runs (tradequeue_test.lua).
--   Frames(env, tick): env.ms = the profiling clock (the tested work moves it on; tick: by this much at every look at it),
--   env.frames = the number of the frame, env.Frame() = the next frame (false when no timer was due),
--   env.AllFrames() = frames until no timer is left
return function(env, tick)
    local queue, now = {}, 100
    env.ms = 1000
    env.frames = 1
    env.GetTime = function() return now end
    env.debugprofilestop = function()
        env.ms = env.ms + (tick or 0)
        return env.ms
    end
    env.C_Timer.After = function(delay, fn) queue[#queue + 1] = { at = now + (delay or 0), fn = fn } end
    function env.Frame()
        now = now + 1 / 64
        env.frames = env.frames + 1
        local due, later = {}, {}
        for _, t in ipairs(queue) do table.insert(t.at <= now and due or later, t) end
        queue = later
        for _, t in ipairs(due) do t.fn() end
        return due[1] ~= nil
    end
    function env.AllFrames()
        for _ = 1, 100000 do
            if not queue[1] then return end
            env.Frame()
        end
        error("the work never ends")
    end
end
