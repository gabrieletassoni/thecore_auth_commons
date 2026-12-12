# frozen_string_literal: true

require 'test_helper'

# AUTH-091, AUTH-092 (#53): the paths LoginFailureThrottle watches, and its answer's language,
# against the middleware alone (the Dummy app has no model_driven_api routes).
class LoginFailureThrottlePathsTest < ActiveSupport::TestCase
  REFUSING_APP = ->(_env) { [401, {}, ['refused']] }

  setup do
    @default_store = ThecoreAuthCommons::LoginFailureThrottle.store
    ThecoreAuthCommons::LoginFailureThrottle.store = ActiveSupport::Cache::MemoryStore.new
    @throttle = ThecoreAuthCommons::LoginFailureThrottle.new(REFUSING_APP)
    travel_to Time.utc(2026, 12, 12, 10, 0, 5)
  end

  teardown do
    travel_back
    ThecoreAuthCommons::LoginFailureThrottle.store = @default_store
    ENV.delete('RAILS_RELATIVE_URL_ROOT')
  end

  test "AUTH-091 model_driven_api's OAuth callbacks are watched" do
    %w[/auth/google/callback /api/v2/auth/google_oauth2/callback].each_with_index do |path, i|
      ip = "203.0.113.#{i + 1}"
      20.times { call(path, ip: ip) }

      assert_equal 429, call(path, ip: ip).first, path
    end
  end

  test 'AUTH-091 the watched paths are found after RAILS_RELATIVE_URL_ROOT' do
    ENV['RAILS_RELATIVE_URL_ROOT'] = '/mytask/'
    20.times { call('/mytask/users/sign_in', method: 'POST') }

    assert_equal 429, call('/mytask/users/sign_in', method: 'POST').first
    assert_equal 429, call('/mytask/api/v2/authenticate', method: 'POST').first
    assert_equal 401, call('/mytask/other', method: 'POST').first
  end

  test 'AUTH-092 the answer is in the language the browser asks, English otherwise' do
    20.times { call('/users/sign_in', method: 'POST') }

    assert_equal 'Troppi accessi falliti: riprova tra 55 secondi.',
                 call('/users/sign_in', method: 'POST', language: 'it-IT,it;q=0.9').last.join
    assert_equal 'Too many failed login attempts: retry in 55 seconds.',
                 call('/users/sign_in', method: 'POST', language: 'de').last.join
    assert_equal({ 'error' => 'Troppi accessi falliti: riprova tra 55 secondi.' },
                 JSON.parse(call('/api/v2/authenticate', method: 'POST', language: 'it').last.join))
  end

  test 'AUTH-087 a 500 is not a failure' do
    broken = ThecoreAuthCommons::LoginFailureThrottle.new(->(_env) { [500, {}, ['boom']] })
    21.times { broken.call(Rack::MockRequest.env_for('/users/sign_in', method: 'POST', 'REMOTE_ADDR' => '203.0.113.7')) }

    assert_equal 500, broken.call(Rack::MockRequest.env_for('/users/sign_in', method: 'POST',
                                                                              'REMOTE_ADDR' => '203.0.113.7')).first
  end

  test 'AUTH-088 a negative or non-numeric limit means 20' do
    %w[-3 abc].each do |value|
      ENV['THECORE_LOGIN_FAILURES_PER_MINUTE'] = value
      assert_equal 20, ThecoreAuthCommons::LoginFailureThrottle.limit, value
    end
  ensure
    ENV.delete('THECORE_LOGIN_FAILURES_PER_MINUTE')
  end

  private

  def call(path, method: 'GET', ip: '203.0.113.9', language: nil)
    env = Rack::MockRequest.env_for(path, method: method, 'REMOTE_ADDR' => ip)
    env['HTTP_ACCEPT_LANGUAGE'] = language if language
    @throttle.call(env)
  end
end
