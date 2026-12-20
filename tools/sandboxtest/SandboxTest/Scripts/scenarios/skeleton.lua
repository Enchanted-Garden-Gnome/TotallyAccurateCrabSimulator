-- Direct scenario (headless or windowed): the sandbox mod is installed and both of its parts are alive.
return function(T)
    T.check(type(TACS_SetTeam) == "function", "native functions present")
    T.check(type(TACS_IsSandbox) == "function" and TACS_IsSandbox() == false, "sandbox off at start")
    local ok, log = pcall(T.require, "log")
    T.check(ok and type(log) == "table" and type(log.info) == "function", "Lua modules load")
    T.done()
end
