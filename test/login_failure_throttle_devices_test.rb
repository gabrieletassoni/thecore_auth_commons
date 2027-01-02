# frozen_string_literal: true

require 'test_helper'

# AUTH-101, AUTH-102 (#64): LoginFailureThrottle on model_driven_api's Registered device endpoints,
# against the middleware alone (the Dummy app has no model_driven_api routes).
class LoginFailureThrottleDevicesTest < ActiveSupport::TestCase
  IP = '203.0.113.9'
  VARIABLES = %w[THECORE_DEVICE_LOGIN THECORE_LOGIN_FAILURES_PER_MINUTE RAILS_RELATIVE_URL_ROOT].freeze
  ENDPOINTS = %w[registration challenge session].flat_map do |endpoint|
    %w[v2 v3].map { |version| "/api/#{version}/auth/device/#{endpoint}" }
  end.freeze

  setup do
    @default_store = ThecoreAuthCommons::LoginFailureThrottle.store
    ThecoreAuthCommons::LoginFailureThrottle.store = ActiveSupport::Cache::MemoryStore.new
    @environment = VARIABLES.index_with { |name| ENV.fetch(name, nil) }
    VARIABLES.each { |name| ENV.delete(name) }
    ENV['THECORE_DEVICE_LOGIN'] = 'enabled'
    travel_to Time.utc(2026, 12, 12, 10, 0, 5)
  end

  teardown do
    travel_back
    ThecoreAuthCommons::LoginFailureThrottle.store = @default_store
    @environment.each { |name, value| ENV[name] = value }
  end

  test 'AUTH-101 refused device calls count with the other failed logins of the IP' do
    19.times { post_to('/api/v2/authenticate') }
    assert_equal 401, post_to('/api/v3/auth/device/registration')

    [*ENDPOINTS, '/users/sign_in', '/api/v2/authenticate'].each do |path|
      assert_equal 429, post_to(path, app: 200), path
    end
    assert_equal 200, post_to('/api/v2/auth/device/session', app: 200, ip: '198.51.100.7')
  end

  test 'AUTH-101 a 401 of each device endpoint counts' do
    ENV['THECORE_LOGIN_FAILURES_PER_MINUTE'] = '1'
    ENDPOINTS.each_with_index do |path, i|
      ip = "198.51.100.#{i + 1}"

      assert_equal [401, 429], [post_to(path, ip: ip), post_to(path, ip: ip)], path
    end
  end

  test 'AUTH-101 successes, and refusals that are no guess at a code or a key, never count' do
    [200, 201, 400, 403, 422, 500].each do |status|
      25.times { ENDPOINTS.each { |path| assert_equal status, post_to(path, app: status), path } }
    end
  end

  test 'AUTH-101 the device endpoints are found after RAILS_RELATIVE_URL_ROOT' do
    ENV['RAILS_RELATIVE_URL_ROOT'] = '/myapp'
    20.times { post_to('/myapp/api/v2/auth/device/session') }

    ENDPOINTS.each { |path| assert_equal 429, post_to("/myapp#{path}"), path }
  end

  test 'AUTH-101 the limit is lowered per installation and 0 turns it off' do
    ENV['THECORE_LOGIN_FAILURES_PER_MINUTE'] = '3'

    assert_equal [401, 401, 401, 429], Array.new(4) { post_to('/api/v2/auth/device/registration') }

    ENV['THECORE_LOGIN_FAILURES_PER_MINUTE'] = '0'

    assert_equal [401], Array.new(30) { post_to('/api/v2/auth/device/registration') }.uniq
  end

  test 'AUTH-102 without device login its paths are any other path: never counted nor limited' do
    [nil, '', 'other'].each do |value|
      ENV['THECORE_DEVICE_LOGIN'] = value
      25.times { ENDPOINTS.each { |path| assert_equal 401, post_to(path), "#{value.inspect} #{path}" } }

      assert_equal 200, post_to('/users/sign_in', app: 200)
    end

    20.times { post_to('/users/sign_in') }

    ENDPOINTS.each { |path| assert_equal 401, post_to(path), path }
  end

  test 'AUTH-102 only the POST to the three endpoints is watched' do
    20.times { post_to('/api/v2/auth/device/session') }

    assert_equal 401, call('/api/v2/auth/device/session', method: 'GET')
    assert_equal 401, post_to('/api/v2/auth/device/other')
  end

  private

  def post_to(path, **) = call(path, method: 'POST', **)

  # The answer's status; `app` is the one of the app behind the middleware.
  def call(path, method:, app: 401, ip: IP)
    throttle = ThecoreAuthCommons::LoginFailureThrottle.new(->(_env) { [app, {}, ['']] })
    throttle.call(Rack::MockRequest.env_for(path, method: method, 'REMOTE_ADDR' => ip)).first
  end
end
