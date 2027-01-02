local function hold(name)
    return {{"hold", name}}
end

return {
    agents = {"tern", "tern-gui", "tern-desktop", "tern-daemon", "tern-server", "tern-wrapped"},
    cpu_units = {"app-so.stencil.tern.daemon-*.scope", "agents.slice", "desk.slice"},

    away = function()
        return hold("lighting")
    end,

    night = function(state)
        if not state.profile_held then
            return hold("quiet-power")
        end
    end,
}
