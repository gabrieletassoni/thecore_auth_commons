# frozen_string_literal: true

require 'open3'

# The OAuth providers of an environment, for the tests of what it turns on. They are read at boot, so
# `boot` starts the Dummy app in its own process and reads RESULT_* markers (SimpleCov prints its summary
# at exit, merged into every Ruby subprocess by the CI line: never read the last line).
module OauthProviderEnvironment
  PROVIDER_VARIABLES = %w[GOOGLE_CLIENT_ID GOOGLE_CLIENT_SECRET ENTRA_CLIENT_ID ENTRA_CLIENT_SECRET
                          ENTRA_TENANT_ID].freeze
  ENTRA = { 'ENTRA_CLIENT_ID' => 'eid', 'ENTRA_CLIENT_SECRET' => 'esecret', 'ENTRA_TENANT_ID' => 'tenant-1' }.freeze

  PROBE = <<~'RUBY'
    ENV.delete('REDIS_URL')
    require 'rails'
    log = StringIO.new
    Rails.logger = ActiveSupport::Logger.new(log)
    require File.expand_path('test/dummy/config/environment', Dir.pwd)
    puts "RESULT_LOG=#{log.string.lines.grep(/Entra ID/).map(&:chomp).join(' | ')}"
    helpers = Rails.application.routes.url_helpers
    puts "RESULT_PROVIDERS=#{User.omniauth_providers.join(',')}"
    puts "RESULT_OAUTH=#{ThecoreAuthCommons.oauth_vars?}"
    %w[google microsoft].each do |name|
      puts "RESULT_ROUTE_#{name}=#{helpers.public_send("user_#{name}_omniauth_callback_path") rescue 'none'}"
      # The real stack; the token check of the start is AUTH-063's, switched off here.
      OmniAuth.config.request_validation_phase = nil
      env = Rack::MockRequest.env_for("/users/auth/#{name}", method: 'POST')
      puts "RESULT_START_#{name}=#{Rails.application.call(env)[1]['location'] || 'none'}"
    end
  RUBY

  def with_provider_env(values)
    saved = ENV.to_h.slice(*PROVIDER_VARIABLES)
    PROVIDER_VARIABLES.each { |name| ENV.delete(name) }
    ENV.update(values)
    yield
  ensure
    PROVIDER_VARIABLES.each { |name| ENV.delete(name) }
    ENV.update(saved)
  end

  def boot(env)
    clean = PROVIDER_VARIABLES.index_with { nil }
    output, status = Open3.capture2e(clean.merge('RAILS_ENV' => 'test').merge(env), RbConfig.ruby, '-e', PROBE,
                                     chdir: ThecoreAuthCommons::Engine.root.to_s)
    assert status.success?, output
    output.lines.grep(/\ARESULT_/).to_h { |line| line.chomp.delete_prefix('RESULT_').split('=', 2) }
  end
end
