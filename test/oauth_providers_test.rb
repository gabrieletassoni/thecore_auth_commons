# frozen_string_literal: true

require 'test_helper'
require 'open3'

# AUTH-062: the providers come from the environment, read at boot, so each case boots the Dummy app
# in its own process and reads RESULT_* markers (SimpleCov prints its summary at exit, merged into
# every Ruby subprocess by the CI line: never read the last line).
class OauthProvidersTest < ActiveSupport::TestCase
  PROBE = <<~'RUBY'
    ENV.delete('REDIS_URL')
    require File.expand_path('test/dummy/config/environment', Dir.pwd)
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

  test 'AUTH-062 no provider without their variables' do
    result = boot({})

    assert_equal '', result['PROVIDERS']
    assert_equal 'false', result['OAUTH']
    assert_equal %w[none none], [result['ROUTE_google'], result['ROUTE_microsoft']]
  end

  test 'AUTH-062 Google with both variables, as google, with its settings' do
    result = boot('GOOGLE_CLIENT_ID' => 'gid', 'GOOGLE_CLIENT_SECRET' => 'gsecret')

    assert_equal 'google', result['PROVIDERS']
    assert_equal '/users/auth/google/callback', result['ROUTE_google']
    start = Rack::Utils.parse_query(URI(result['START_google']).query)
    assert_equal ['email profile', 'select_account', 'online'], start.values_at('scope', 'prompt', 'access_type')
    assert_equal 'none', result['START_microsoft']
  end

  test 'AUTH-062 Entra ID with its three variables, as microsoft, on the tenant' do
    result = boot('ENTRA_CLIENT_ID' => 'eid', 'ENTRA_CLIENT_SECRET' => 'esecret', 'ENTRA_TENANT_ID' => 'tenant-1')

    assert_equal 'microsoft', result['PROVIDERS']
    assert_equal '/users/auth/microsoft/callback', result['ROUTE_microsoft']
    start = URI(result['START_microsoft'])
    assert_includes start.path, '/tenant-1/'
    assert_equal ['openid profile email User.Read', 'code', 'select_account'],
                 Rack::Utils.parse_query(start.query).values_at('scope', 'response_type', 'prompt')
  end

  test 'AUTH-062 a missing variable leaves the provider off' do
    result = boot('GOOGLE_CLIENT_ID' => 'gid', 'ENTRA_CLIENT_ID' => 'eid', 'ENTRA_CLIENT_SECRET' => 'esecret')

    assert_equal '', result['PROVIDERS']
  end

  test 'AUTH-099 the settings of each configured provider, for another OmniAuth stack' do
    entra = { 'ENTRA_CLIENT_ID' => 'eid', 'ENTRA_CLIENT_SECRET' => 'esecret', 'ENTRA_TENANT_ID' => 'tenant-1' }
    with_provider_env('GOOGLE_CLIENT_ID' => 'gid', 'GOOGLE_CLIENT_SECRET' => 'gsecret', **entra) do
      google, microsoft = ThecoreAuthCommons.oauth_providers.values_at('google', 'microsoft')

      assert_equal :google_oauth2, google[:strategy]
      assert_equal %w[gid gsecret google], google[:options].values_at(:client_id, :client_secret, :name)
      assert_equal :entra_id, microsoft[:strategy]
      assert_equal %w[eid tenant-1 microsoft], microsoft[:options].values_at(:client_id, :tenant_id, :name)
    end
  end

  test 'AUTH-099 a provider without its variables has no settings' do
    with_provider_env('GOOGLE_CLIENT_ID' => 'gid', 'GOOGLE_CLIENT_SECRET' => 'gsecret') do
      assert_equal ['google'], ThecoreAuthCommons.oauth_providers.keys
    end
    with_provider_env({}) { assert_empty ThecoreAuthCommons.oauth_providers }
  end

  private

  PROVIDER_VARIABLES = %w[GOOGLE_CLIENT_ID GOOGLE_CLIENT_SECRET ENTRA_CLIENT_ID ENTRA_CLIENT_SECRET
                          ENTRA_TENANT_ID].freeze
  private_constant :PROVIDER_VARIABLES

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
