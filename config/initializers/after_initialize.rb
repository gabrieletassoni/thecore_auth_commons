Rails.application.configure do
    config.after_initialize do
        # In development be sure to load all the namespaces
        # in order to have working reflection
        Zeitwerk::Loader.eager_load_all if Rails.env.development?
    end

    # The host's Ability gets the layers at boot and again after every code reload in development,
    # which replaces Ability with a fresh class (AUTH-036): after_initialize ran only once, so a
    # reload left every user, admin included, with no rule until the server restarted.
    config.to_prepare do
        Ability.include(ThecoreAuthCommonsCanCanCanConcern)
    end
end
