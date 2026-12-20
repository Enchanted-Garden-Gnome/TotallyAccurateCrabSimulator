-- Logging for the sandbox: every line goes to ue4ss/UE4SS.log with the prefix "[TACS]".
local log = {}

function log.info(fmt, ...)
    print("[TACS] " .. string.format(fmt, ...) .. "\n")
end

-- Wraps fn so an error is logged ("error in <what>: ...") instead of breaking the caller.
function log.guarded(what, fn)
    return function(...)
        local ok, err = pcall(fn, ...)
        if not ok then log.info("error in %s: %s", what, tostring(err)) end
    end
end

return log
