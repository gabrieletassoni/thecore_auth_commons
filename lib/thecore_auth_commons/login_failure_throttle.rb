require "ipaddr"

module ThecoreAuthCommons
  # Per-IP limit on failed logins (private ticket 6052, R6 of host
  # docs/research/admin-access-strong-security.md; release/3, so backward compatible).
  #
  # Only failures count: users behind one NAT, or an integration that signs in often, never meet
  # the limit with the right password. After THECORE_LOGIN_FAILURES_PER_MINUTE (default 20, 0 turns
  # it off) failed attempts within the current minute from one IP, every login attempt from that IP
  # answers 429 until the minute is over. Nothing else changes: no per-account suspension and no
  # uniform error messages, which are release/4 (host ADR 0040).
  #
  # The IP is the connection's peer, unless that peer is a trusted proxy
  # (config.action_dispatch.trusted_proxies, private networks by default): only then is it
  # ActionDispatch's remote_ip, read from X-Forwarded-For. remote_ip alone would believe an
  # X-Forwarded-For sent straight to Puma by anyone, so each forged address would get its own count. A failure is only known from the
  # response, which is why this is a middleware and not a rack-attack rule.
  #
  # The count is one per installation, whatever the number of Puma workers: it lives in the app's own
  # PostgreSQL (LoginFailureCounts, #58; thecore ADR 0017, amendment 2026-12-22), and in this process's
  # memory only while the table can't be used. In the test environment nothing is counted. It is
  # read before the login and written after a failure, with no lock in between: requests already in
  # flight when the limit is reached may still get through.
  class LoginFailureThrottle
    DEFAULT_LIMIT = 20
    PERIOD = 60 # seconds

    # POST /users/sign_in and /api/vN/authenticate, any method on the OAuth callbacks: the web ones
    # (/users/auth/<provider>/callback) and model_driven_api's (/auth/<provider>/callback,
    # /api/vN/auth/<provider>/callback) (AUTH-091). Matched on #app_path, with any format a route takes.
    FORMAT = %r{(\.[^/.?]+)?}
    LOGIN_POST_PATH = %r{\A/(users/sign_in|api/v\d+/authenticate)#{FORMAT}\z}
    OAUTH_CALLBACK_PATH = %r{\A(/users|/api/v\d+)?/auth/[^/]+/callback#{FORMAT}\z}
    # model_driven_api's Registered device endpoints, watched only with THECORE_DEVICE_LOGIN=enabled: without
    # it these paths are any other path of the API (AUTH-101, AUTH-102).
    DEVICE_POST_PATH = %r{\A/api/v\d+/auth/device/(registration|challenge|session)#{FORMAT}\z}
    SIGN_IN_REDIRECT_PATH = %r{/users/sign_in/?\z}
    STORE_LOCK = Mutex.new

    class << self
      attr_writer :store

      # Built once: the first requests of a process arrive on several Puma threads at the same time,
      # and two stores would split what is counted in memory.
      def store
        @store || STORE_LOCK.synchronize { @store ||= build_store }
      end

      def limit
        value = Integer(ENV.fetch("THECORE_LOGIN_FAILURES_PER_MINUTE", DEFAULT_LIMIT.to_s), exception: false)
        value.nil? || value.negative? ? DEFAULT_LIMIT : value
      end

      private

      def build_store
        # Test suites of host apps and ATOMs sign in and fail many times a minute from 127.0.0.1:
        # there nothing is counted unless a test sets a store (as this gem's own tests do).
        return ActiveSupport::Cache::NullStore.new if Rails.env.test?

        LoginFailureCounts.new
      end
    end

    def initialize(app)
      @app = app
    end

    def call(env)
      limit = self.class.limit
      return @app.call(env) unless limit.positive? && login_attempt?(env)

      request = ActionDispatch::Request.new(env)
      key = "#{client_ip(request)}:#{Time.now.to_i / PERIOD}"
      return too_many(request) if store.read(key, raw: true).to_i >= limit

      # Read before the call: Warden's failure app rewrites PATH_INFO to /unauthenticated.
      oauth_callback = OAUTH_CALLBACK_PATH.match?(app_path(env))
      status, headers, body = @app.call(env)
      store.increment(key, 1, expires_in: PERIOD * 2) if failed?(env, status, headers, oauth_callback)
      [status, headers, body]
    end

    private

    def store
      self.class.store
    end

    def client_ip(request)
      peer = request.remote_addr.to_s
      trusted_proxy?(peer) ? request.remote_ip : peer
    end

    def trusted_proxy?(address)
      ip = IPAddr.new(address)
      proxies = Rails.application.config.action_dispatch.trusted_proxies || ActionDispatch::RemoteIp::TRUSTED_PROXIES
      Array(proxies).any? { |proxy| proxy.is_a?(IPAddr) ? proxy.include?(ip) : proxy.to_s == address }
    rescue IPAddr::InvalidAddressError
      false
    end

    def login_attempt?(env)
      path = app_path(env)
      (env["REQUEST_METHOD"] == "POST" && (LOGIN_POST_PATH.match?(path) || device_login?(path))) ||
        OAUTH_CALLBACK_PATH.match?(path)
    end

    def device_login?(path)
      DEVICE_POST_PATH.match?(path) && ENV["THECORE_DEVICE_LOGIN"] == "enabled"
    end

    # PATH_INFO as the router reads it (its own normalization), without the RAILS_RELATIVE_URL_ROOT prefix
    # the routes are drawn under (AUTH-091).
    def app_path(env)
      path = ActionDispatch::Journey::Router::Utils.normalize_path(env["PATH_INFO"])
      root = ENV["RAILS_RELATIVE_URL_ROOT"].to_s.chomp("/")
      root.present? && path.start_with?("#{root}/") ? path.delete_prefix(root) : path
    end

    # 401: a wrong password or a refused (locked) user, on the web form and on the API, or a device's code,
    # key or challenge that is not good. A device's other refusals are no guess, so they don't count: 403
    # (revoked, refused User) comes only after the code or the key is proved, 422 and 400 before they are
    # tried (AUTH-101). An OAuth callback fails through OmniAuth (omniauth.error) or by sending the user
    # back to the sign-in form.
    def failed?(env, status, headers, oauth_callback)
      return true if status.to_i == 401
      return false unless oauth_callback

      location = headers["location"] || headers["Location"]
      env["omniauth.error"].present? || env["omniauth.error.type"].present? ||
        (status.to_i.between?(300, 399) && SIGN_IN_REDIRECT_PATH.match?(URI.parse(location.to_s).path.to_s))
    rescue URI::InvalidURIError
      false
    end

    # The first language of Accept-Language the app has, else the default one (AUTH-092).
    def locale_of(request)
      asked = request.get_header("HTTP_ACCEPT_LANGUAGE").to_s.split(",").map { |tag| tag.split(";").first.to_s.strip[0, 2] }
      asked.find { |code| I18n.available_locales.map(&:to_s).include?(code) } || I18n.default_locale
    end

    def too_many(request)
      retry_after = (PERIOD - (Time.now.to_i % PERIOD)).to_s
      Rails.logger.warn("[LoginFailureThrottle] #{client_ip(request)} over #{self.class.limit} failed logins a minute: 429 on #{request.path}")
      message = I18n.with_locale(locale_of(request)) do
        I18n.t("thecore_auth_commons.login_failure_throttle.too_many", seconds: retry_after)
      end
      if app_path(request.env).start_with?("/api/")
        [429, { "content-type" => "application/json", "retry-after" => retry_after }, [{ error: message }.to_json]]
      else
        [429, { "content-type" => "text/plain; charset=utf-8", "retry-after" => retry_after }, [message]]
      end
    end
  end
end
