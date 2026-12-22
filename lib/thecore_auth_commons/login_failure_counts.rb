# frozen_string_literal: true

module ThecoreAuthCommons
  # LoginFailureThrottle's default store (#58): the count is in the app's own PostgreSQL (table
  # login_failure_counts), so every process of an installation shares it. It answers the two calls
  # of ActiveSupport::Cache::Store the throttle makes, with the throttle's "<ip>:<minute>" keys.
  #
  # Plain SQL and no model: a model would show in RailsAdmin and in model_driven_api's API.
  # Each statement borrows a connection and gives it back at once: the middleware wraps the whole
  # request, which must not find the pool one connection short.
  #
  # When the table can't be read or written (database down, migration not run yet) the failure is
  # counted in this process's memory instead, so the limit still holds here and the throttle never
  # turns a login into a 500. What memory holds is never in the table: the count is their sum.
  class LoginFailureCounts
    def initialize
      @memory = ActiveSupport::Cache::MemoryStore.new
      @warning_lock = Mutex.new
    end

    # Any error is rescued: whatever is wrong with the table, the login must get its own answer.
    def read(key, **)
      in_memory = @memory.read(key, raw: true).to_i
      in_memory + select_failures(*split(key))
    rescue StandardError => e
      warn_once_a_minute(e)
      in_memory
    end

    def increment(key, amount = 1, expires_in: nil)
      ip, minute = split(key)
      failures = add_failures(ip, minute, amount)
      # Once per address and minute is enough to keep the table to the last minutes' addresses.
      delete_expired(minute) if failures == amount
      failures
    rescue StandardError => e
      warn_once_a_minute(e)
      @memory.increment(key, amount, expires_in: expires_in)
    end

    private

    def warn_once_a_minute(error)
      minute = Time.now.to_i / 60
      @warning_lock.synchronize do
        return if @warned_minute == minute

        @warned_minute = minute
      end
      Rails.logger.warn('[LoginFailureThrottle] login_failure_counts unavailable, counting in memory of this process ' \
                        "only: #{error.class}: #{error.message.lines.first.to_s.strip}")
    end

    # An IPv6 address has colons too: the minute is after the last one.
    def split(key)
      ip, _, minute = key.rpartition(':')
      [ip, minute.to_i]
    end

    def select_failures(ip, minute)
      query('SELECT failures FROM login_failure_counts WHERE ip = ? AND minute = ?', ip, minute).to_i
    end

    # One atomic statement: concurrent failures wait for each other's row and none is lost.
    def add_failures(ip, minute, amount)
      query(<<~SQL.squish, ip, minute, amount)
        INSERT INTO login_failure_counts (ip, minute, failures) VALUES (?, ?, ?)
        ON CONFLICT (ip, minute) DO UPDATE SET failures = login_failure_counts.failures + EXCLUDED.failures
        RETURNING failures
      SQL
    end

    # The previous minute stays, for a process whose clock is a little behind this one's.
    # SKIP LOCKED: two processes deleting the same rows never wait for each other. Its own rescue: the
    # failure is already counted, a second count in memory would double it.
    def delete_expired(minute)
      query(<<~SQL.squish, minute - 1)
        DELETE FROM login_failure_counts WHERE (ip, minute) IN
          (SELECT ip, minute FROM login_failure_counts WHERE minute < ? FOR UPDATE SKIP LOCKED)
      SQL
    rescue StandardError => e
      warn_once_a_minute(e)
    end

    def query(sql, *binds)
      ActiveRecord::Base.connection_pool.with_connection do |connection|
        connection.uncached { connection.select_value(ActiveRecord::Base.sanitize_sql([sql, *binds])) }
      end
    end
  end
end
