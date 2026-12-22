# frozen_string_literal: true

require 'minitest/mock'

# Failed logins through the middleware alone, also from other processes (AUTH-090).
module LoginFailureThrottleHelpers
  IP = '203.0.113.5'
  REFUSING_APP = ->(_env) { [401, {}, ['refused']] }

  def with_limit(limit)
    ENV['THECORE_LOGIN_FAILURES_PER_MINUTE'] = limit.to_s
    yield
  ensure
    ENV.delete('THECORE_LOGIN_FAILURES_PER_MINUTE')
  end

  def in_parallel_processes(count)
    pids = Array.new(count) do
      fork do
        yield
        exit!(0)
      end
    end
    pids.each { |pid| assert_predicate Process.wait2(pid).last, :success? }
  end

  def with_log
    log = StringIO.new
    logger = Rails.logger
    Rails.logger = ActiveSupport::Logger.new(log)
    [yield, log.string]
  ensure
    Rails.logger = logger
  end

  # What a running app uses: in the test environment nothing would be counted.
  def use_production_store
    ThecoreAuthCommons::LoginFailureThrottle.store = nil
    Rails.stub(:env, ActiveSupport::EnvironmentInquirer.new('production')) do
      ThecoreAuthCommons::LoginFailureThrottle.store
    end
  end

  def attempt(ip: IP, app: REFUSING_APP)
    env = Rack::MockRequest.env_for('/users/sign_in', method: 'POST', 'REMOTE_ADDR' => ip)
    ThecoreAuthCommons::LoginFailureThrottle.new(app).call(env).first
  end

  # Runs the block in `count` forked processes, one after the other, and answers what each returned.
  def in_processes(count, &block)
    Array.new(count) do
      reader, writer = IO.pipe
      pid = fork { answer_through(writer, &block) }
      writer.close
      result = reader.read
      Process.wait(pid)
      JSON.parse(result).first
    end
  end

  def answer_through(writer)
    writer.write(JSON.generate([yield]))
    writer.close
    exit!(0)
  end
end
