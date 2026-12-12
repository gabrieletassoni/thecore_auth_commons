require "test_helper"

# Only a POST starts the OAuth request phase (GitHub #9): the CSRF check on the start
# (omniauth-rails_csrf_protection, required by thecore_ui_commons) covers POST only, so a GET would
# let any page start a sign-in in a visitor's browser. Devise's "Sign in with ..." control is a
# button_to, a POST with the token. The strategy runs against this gem's global OmniAuth config.
# This dummy doesn't load omniauth-rails_csrf_protection (thecore_ui_commons does, and tests it), so
# the token check here is OmniAuth's own default validator, which keeps its token in session[:csrf].
class OmniauthRequestMethodsTest < ActiveSupport::TestCase
  PROVIDER_HOST = "accounts.google.com".freeze
  PROVIDER = "google".freeze
  # What a request the strategy doesn't handle falls through to.
  PASS_THROUGH_APP = ->(_env) { [404, {}, ["not an OmniAuth request"]] }

  test "AUTH-063 a GET to the request phase does not start the flow" do
    status, headers, = start_flow(method: "GET")

    assert_equal 404, status
    assert_no_match(/#{PROVIDER_HOST}/o, headers["Location"].to_s)
  end

  test "AUTH-063 a POST with the session's authenticity token redirects to the provider" do
    token = SecureRandom.base64(32)
    status, headers, = start_flow(method: "POST", session: { csrf: token },
                                  params: { "authenticity_token" => token })

    assert_equal 302, status
    assert_match(/#{PROVIDER_HOST}/o, headers["Location"])
  end

  test "AUTH-063 a POST without an authenticity token is refused" do
    refused = ->(env) { [403, {}, [env["omniauth.error.type"].to_s]] }
    with_omniauth_config(on_failure: refused) do
      status, headers, body = start_flow(method: "POST")

      assert_equal [403, ["authenticity_error"]], [status, body]
      assert_no_match(/#{PROVIDER_HOST}/o, headers["Location"].to_s)
    end
  end

  test "AUTH-063 GET is neither allowed nor silenced" do
    assert_equal [:post], OmniAuth.config.allowed_request_methods.map(&:to_sym)
    assert_not OmniAuth.config.silence_get_warning
  end

  private

  def start_flow(method:, session: {}, params: {})
    strategy = OmniAuth::Strategies::GoogleOauth2.new(PASS_THROUGH_APP, "client-id", "client-secret", name: PROVIDER)
    env = Rack::MockRequest.env_for("#{OmniAuth.config.path_prefix}/#{PROVIDER}", method: method, params: params,
                                    "rack.session" => session, "rack.session.options" => {})
    strategy.call(env)
  end

  def with_omniauth_config(**settings)
    saved = settings.keys.index_with { |key| OmniAuth.config.public_send(key) }
    settings.each { |key, value| OmniAuth.config.public_send("#{key}=", value) }
    yield
  ensure
    saved.each { |key, value| OmniAuth.config.public_send("#{key}=", value) }
  end
end
