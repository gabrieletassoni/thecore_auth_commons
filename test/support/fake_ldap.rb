# frozen_string_literal: true

# Fake LDAP for the sign-in and align_user tests (no LDAP server in CI).
module FakeLdap
  LDAP_PASSWORD = 'Ldap-Pass-1!'

  # A server named ldap.good answers the entries in FakeDirectory.entries for LDAP_PASSWORD;
  # any other server is contacted for real.
  module FakeDirectory
    mattr_accessor :entries, default: {}

    def auth_on_single_server(server)
      return super unless server.host == 'ldap.good'

      entry = FakeDirectory.entries[email]
      entry if entry && password == FakeLdap::LDAP_PASSWORD
    end
  end
  Ldap::Authenticator.prepend(FakeDirectory)

  # A directory at ldap.fake for the real auth_on_single_server path (AUTH-049): admin cn=admin /
  # s3cret; entries in FakeNetLdap.entries, each binding with LDAP_PASSWORD; filters recorded.
  module FakeNetLdap
    OperationResult = Struct.new(:code, :message)
    mattr_accessor :entries, default: []
    mattr_accessor :filters, default: []
    mattr_accessor :search_args, default: []
    mattr_accessor :result_code, default: 0

    def bind(*)
      return super unless host == 'ldap.fake'

      auth = instance_variable_get(:@auth)
      (auth[:username] == 'cn=admin' && auth[:password] == 's3cret') ||
        (FakeNetLdap.entries.map(&:dn).include?(auth[:username]) && auth[:password] == FakeLdap::LDAP_PASSWORD)
    end

    def search(base:, filter:, **args, &)
      return super unless host == 'ldap.fake'

      FakeNetLdap.filters << [base, filter.to_s]
      FakeNetLdap.search_args << args
      FakeNetLdap.entries.select { |e| filter.match(e) }.each(&)
      FakeNetLdap.result_code.zero?
    end

    def get_operation_result # rubocop:disable Naming/AccessorMethodName -- net-ldap's own name
      return super unless host == 'ldap.fake'

      OperationResult.new(FakeNetLdap.result_code, FakeNetLdap.result_code.zero? ? 'Success' : 'Size Limit Exceeded')
    end
  end
  Net::LDAP.prepend(FakeNetLdap)

  def ldap_server(host, priority:, port: 389)
    LdapServer.create!(host: host, port: port, priority: priority, base_dn: 'dc=example,dc=com',
                       admin_user: 'cn=admin', admin_password: 's3cret', auth_field: 'mail')
  end

  def entry(email, groups: [], **attributes)
    Net::LDAP::Entry.new("cn=#{email},dc=example,dc=com").tap do |e|
      e[:mail] = [email]
      e[:memberOf] = groups
      attributes.each { |key, value| e[key] = Array(value) }
    end
  end
end
