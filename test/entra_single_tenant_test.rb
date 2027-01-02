# frozen_string_literal: true

require 'test_helper'
require_relative 'support/oauth_provider_environment'

# AUTH-100: Entra ID sign-in needs a single tenant.
class EntraSingleTenantTest < ActiveSupport::TestCase
  include OauthProviderEnvironment

  test 'AUTH-100 Entra ID on a shared tenant is off and the log says why, Google stays' do
    result = boot('GOOGLE_CLIENT_ID' => 'gid', 'GOOGLE_CLIENT_SECRET' => 'gsecret', **ENTRA,
                  'ENTRA_TENANT_ID' => 'common')

    assert_equal 'google', result['PROVIDERS']
    assert_equal 'none', result['ROUTE_microsoft']
    assert_equal 'none', result['START_microsoft']
    assert_equal '/users/auth/google/callback', result['ROUTE_google']
    assert_includes result['START_google'], 'accounts.google.com'
    assert_match(/Entra ID sign-in is off: ENTRA_TENANT_ID is "common".*single tenant/, result['LOG'])
  end

  test 'AUTH-100 Entra ID on a shared tenant alone leaves no provider and no route' do
    result = boot(**ENTRA, 'ENTRA_TENANT_ID' => 'organizations')

    assert_equal ['', 'false', 'none'], result.values_at('PROVIDERS', 'OAUTH', 'ROUTE_microsoft')
  end

  test 'AUTH-100 every shared tenant counts, whatever the blanks and the letter case' do
    ['common', 'organizations', 'consumers', '9188040d-6c67-4c5b-b112-36a304b66dad', ' Common ', "ORGANIZATIONS\n",
     '9188040D-6C67-4C5B-B112-36A304B66DAD'].each do |tenant|
      with_provider_env(**ENTRA, 'ENTRA_TENANT_ID' => tenant) do
        assert_not ThecoreAuthCommons.entra_id_vars?, tenant.inspect
        assert_not ThecoreAuthCommons.oauth_vars?, tenant.inspect
        assert_empty ThecoreAuthCommons.oauth_providers, tenant.inspect
      end
    end
  end

  test 'AUTH-100 a single tenant, by id or by domain, keeps Entra ID on' do
    %w[00000000-0000-4000-8000-000000000001 example.onmicrosoft.com common.example.com].each do |tenant|
      with_provider_env(**ENTRA, 'ENTRA_TENANT_ID' => tenant) do
        assert ThecoreAuthCommons.entra_id_vars?, tenant
        assert_equal tenant, ThecoreAuthCommons.oauth_providers.dig('microsoft', :options, :tenant_id)
      end
    end
  end
end
