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
    assert_equal ['openid profile email User.Read', 'code'],
                 Rack::Utils.parse_query(start.query).values_at('scope', 'response_type')
  end

  test 'AUTH-062 a missing variable leaves the provider off' do
    result = boot('GOOGLE_CLIENT_ID' => 'gid', 'ENTRA_CLIENT_ID' => 'eid', 'ENTRA_CLIENT_SECRET' => 'esecret')

    assert_equal '', result['PROVIDERS']
  end

  private

  def boot(env)
    clean = %w[GOOGLE_CLIENT_ID GOOGLE_CLIENT_SECRET ENTRA_CLIENT_ID ENTRA_CLIENT_SECRET ENTRA_TENANT_ID]
            .index_with { nil }
    output, status = Open3.capture2e(clean.merge('RAILS_ENV' => 'test').merge(env), RbConfig.ruby, '-e', PROBE,
                                     chdir: ThecoreAuthCommons::Engine.root.to_s)
    assert status.success?, output
    output.lines.grep(/\ARESULT_/).to_h { |line| line.chomp.delete_prefix('RESULT_').split('=', 2) }
  end
end
