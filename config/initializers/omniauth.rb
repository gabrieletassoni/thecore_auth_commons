include Devise::OmniAuth::UrlHelpers if defined?(Devise::OmniAuth::UrlHelpers)

Rails.application.config.middleware.use OmniAuth::Builder do
  ThecoreAuthCommons.oauth_providers.each_value do |settings|
    provider settings[:strategy], settings[:options]
  end
end
