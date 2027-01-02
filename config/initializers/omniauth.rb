include Devise::OmniAuth::UrlHelpers if defined?(Devise::OmniAuth::UrlHelpers)

if ThecoreAuthCommons.shared_entra_tenant?
  Rails.logger.warn("Entra ID sign-in is off: ENTRA_TENANT_ID is #{ENV['ENTRA_TENANT_ID'].strip.inspect}, a shared " \
                    "tenant. It needs a single tenant: set your own directory (tenant) id.")
end

Rails.application.config.middleware.use OmniAuth::Builder do
  ThecoreAuthCommons.oauth_providers.each_value do |settings|
    provider settings[:strategy], settings[:options]
  end
end
