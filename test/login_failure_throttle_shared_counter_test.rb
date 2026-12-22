# frozen_string_literal: true

require 'test_helper'
require 'support/login_failure_throttle_helpers'

# AUTH-090 (#58): the failed-login count is one per installation, in the app's own PostgreSQL,
# whatever the number of Puma workers. Outside a test transaction: other processes and threads must
# see what each one commits.
class LoginFailureThrottleSharedCounterTest < ActiveSupport::TestCase
  include LoginFailureThrottleHelpers

  self.use_transactional_tests = false

  # The middle of a clock minute, so no test crosses into the next one.
  NOW = Time.utc(2026, 12, 22, 10, 0, 30)

  setup do
    travel_to NOW
    use_production_store
  end

  teardown do
    travel_back
    ActiveRecord::Base.connection.execute('DELETE FROM login_failure_counts')
    ThecoreAuthCommons::LoginFailureThrottle.store = nil
  end

  test 'AUTH-090 the limit applies to the sum of the failures of separate processes' do
    statuses = in_processes(4) { Array.new(10) { attempt } }

    # One after the other: 20 of the 40 reach the login, whichever process receives them.
    assert_equal({ 401 => 20, 429 => 20 }, statuses.flatten.tally)
    assert_equal [429] * 4, in_processes(4) { attempt }, 'every process refuses once over the limit'
  end

  test 'AUTH-090 with the table missing each process counts in memory and warns once a minute' do
    statuses, log = in_processes(1) do
      ActiveRecord::Base.connection.execute('SET search_path TO pg_catalog') # the table is not there
      with_log { Array.new(22) { attempt } }
    end.first

    assert_equal(([401] * 20) + ([429] * 2), statuses)
    assert_equal 1, log.scan('counting in memory').size, log
  end

  test 'AUTH-090 with the database unreachable each process counts in memory and warns once a minute' do
    statuses, log = in_processes(1) do
      config = ActiveRecord::Base.connection_db_config.configuration_hash
      nowhere = { host: '127.0.0.1', port: 1, connection_retries: 0 }
      ActiveRecord::Base.establish_connection(config.except(:url).merge(nowhere))
      with_log { Array.new(22) { attempt } }
    end.first

    assert_equal(([401] * 20) + ([429] * 2), statuses)
    assert_equal 1, log.scan('counting in memory').size, log
  end

  test 'AUTH-090 once the table is back the failures counted in memory still add up' do
    connection = ActiveRecord::Base.connection
    connection.rename_table(:login_failure_counts, :login_failure_counts_away)
    5.times { attempt }
    connection.rename_table(:login_failure_counts_away, :login_failure_counts)

    assert_equal(([401] * 15) + [429], Array.new(16) { attempt })
  ensure
    if connection.table_exists?(:login_failure_counts_away)
      connection.rename_table(:login_failure_counts_away, :login_failure_counts)
    end
  end

  test 'AUTH-090 the next minute starts from zero' do
    20.times { attempt }
    assert_equal 429, attempt

    travel 1.minute

    assert_equal 401, attempt
  end

  test 'AUTH-090 concurrent failures of several processes and threads are all counted' do
    with_limit(41) do
      in_parallel_processes(4) { Array.new(10) { Thread.new { attempt } }.each(&:join) }

      assert_equal [401, 429], [attempt, attempt], '40 counted: one more is allowed, then no other'
    end
  end

  test 'AUTH-090 an IPv6 client has its own count' do
    20.times { attempt(ip: '2001:db8::5') }

    assert_equal 429, attempt(ip: '2001:db8::5')
    assert_equal 401, attempt(ip: '2001:db8::6')
    assert_equal 429, attempt(ip: '2001:db8::5'), 'the cleanup spares the current minute'
  end

  test 'AUTH-090 a restarted process finds the count of the current minute' do
    in_processes(1) { 20.times { attempt } }
    use_production_store

    assert_equal 429, attempt
  end

  test 'AUTH-090 the failures of a new minute delete the expired rows' do
    5.times { |i| attempt(ip: "198.51.100.#{i}") }
    travel 5.minutes
    attempt

    assert_equal [IP], ActiveRecord::Base.connection.select_values('SELECT ip FROM login_failure_counts')
  end

  test 'AUTH-090 no database connection is held while the login runs' do
    held = nil
    app = lambda do |_env|
      held = ActiveRecord::Base.connection_pool.active_connection?
      [401, {}, ['refused']]
    end

    Thread.new { attempt(app: app) }.join

    assert_not held
  end

  test 'AUTH-090 with the limit off the table is neither read nor written' do
    queries = []
    count = ->(*, payload) { queries << payload[:sql] }
    with_limit(0) do
      ActiveSupport::Notifications.subscribed(count, 'sql.active_record') { 3.times { attempt } }
    end

    assert_empty queries
  end
end
