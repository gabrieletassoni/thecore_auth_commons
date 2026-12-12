class LdapServer < ApplicationRecord
  # Tried by priority, then by id: the same order every time (AUTH-073)
  default_scope { order(priority: :asc, id: :asc) }

  # Associations
  include Api::LdapServer
  include RailsAdmin::LdapServer

  # Validations
  validates :host, presence: true
  validates :base_dn, presence: true
  validates :port, numericality: { only_integer: true, in: 1..65_535 }
  validates :priority, numericality: { only_integer: true }
  validates :auth_field, presence: true
  validates :transport,
            inclusion: { in: TRANSPORTS = %w[plain ldaps_unverified ldaps_customer_ca ldaps_system_ca].freeze }
  validate :customer_ca_is_a_certificate, if: -> { transport == "ldaps_customer_ca" }
  before_validation :align_transport_and_use_ssl
  validate :host_and_base_dn_unique_in_any_case

  # Callbacks
  # Users imported from this server outlive it: they become local users, same record and roles,
  # and need a local password set by hand to log in again.
  after_destroy :turn_users_into_local_users

  # admin_password is write-only (host ADR 0046 point 10): the authenticator and test_connection
  # read it, nothing serializes it. `methods:` is dropped too, since attributes,
  # attributes_before_type_cast and friends would carry it, and LdapServer serializes no method.
  WRITE_ONLY_ATTRIBUTES = %w[admin_password].freeze
  # Encrypted at rest (AUTH-079); a password stored in clear before 3.16.0 is still read.
  encrypts :admin_password, support_unencrypted_data: true, **ThecoreAuthCommons.admin_password_encryption
  # Nor shown by inspect (logs, consoles, error reports): [FILTERED] (AUTH-061).
  self.filter_attributes += WRITE_ONLY_ATTRIBUTES

  # The connection every LDAP caller uses (sign-in, import, test_connection), bound as username
  # over the server's transport (AUTH-078).
  def ldap(username:, password:)
    Net::LDAP.new(host: host, port: port, encryption: ldap_encryption,
                  auth: { method: :simple, username: username, password: password })
  end

  # plain: none. LDAPS unverified: any certificate. Customer CA: its PEM as the only trust anchor;
  # system CAs: OpenSSL's defaults; both check the certificate chain and the host name (net-ldap
  # merges tls_options into OpenSSL's DEFAULT_PARAMS, and with no tls_options verifies nothing).
  def ldap_encryption
    case transport
    when "ldaps_unverified"
      { method: :simple_tls, tls_options: { verify_mode: OpenSSL::SSL::VERIFY_NONE, verify_hostname: false } }
    when "ldaps_customer_ca"
      { method: :simple_tls, tls_options: { cert_store: OpenSSL::X509::Store.new.tap { |store| store.add_cert(customer_ca) } } }
    when "ldaps_system_ca"
      { method: :simple_tls, tls_options: OpenSSL::SSL::SSLContext::DEFAULT_PARAMS.dup }
    end
  end

  # True when the stored password was encrypted with another key (SECRET_KEY_BASE changed): it must
  # be typed again. Rails then hands the ciphertext back as if it were clear text (AUTH-079).
  def admin_password_unreadable?
    ActiveRecord::Encryption.encryptor.encrypted?(admin_password.to_s)
  end

  # How logs name a server: never the object, which carries the admin password (AUTH-061).
  def log_name
    "LDAP server #{id} (#{host}:#{port})"
  end

  # model_driven_api >= 3.17.0 leaves these out of v3's JSON:API serializers, which read the
  # columns directly instead of going through serializable_hash.
  def self.write_only_attributes
    WRITE_ONLY_ATTRIBUTES
  end

  def serializable_hash(options = nil)
    options = (options || {}).to_h.symbolize_keys.except(:methods)
    options[:except] = Array(options[:except]) + WRITE_ONLY_ATTRIBUTES.map(&:to_sym)
    options[:only] = Array(options[:only]).map(&:to_s) - WRITE_ONLY_ATTRIBUTES if options[:only]
    super(options).except(*WRITE_ONLY_ATTRIBUTES)
  end

  # Not searchable nor sortable through Ransack (the API's q[...] and s): a filter on it would
  # tell the password character by character.
  def self.ransackable_attributes(auth_object = nil)
    (defined?(super) ? super : column_names) - WRITE_ONLY_ATTRIBUTES
  end

  # The outcome of #test_connection: success? and, when it failed, the reason in message.
  ConnectionResult = Data.define(:success, :message) do
    def success? = success
  end

  # Binds as the admin user and reports whether that worked, and why not. Never raises for a
  # server it cannot reach or bind to: the RailsAdmin test_ldap_server action shows the result.
  # net-ldap raises Net::LDAP::Error for most connection failures, but the bare Errno (a
  # SystemCallError, e.g. ECONNREFUSED) for a single host it cannot connect to.
  def test_connection
    if admin_user.blank? || admin_password.blank?
      return ConnectionResult.new(success: false, message: I18n.t("ldap_server.test_connection.no_admin_credentials"))
    end
    if admin_password_unreadable?
      return ConnectionResult.new(success: false,
                                  message: I18n.t("ldap_server.test_connection.admin_password_unreadable"))
    end

    ldap = ldap(username: admin_user, password: admin_password)
    if ldap.bind
      Rails.logger.info "Connection to LDAP server #{host} successful."
      ConnectionResult.new(success: true, message: nil)
    else
      reason = ldap.get_operation_result.message
      Rails.logger.info "Connection to LDAP server #{host} failed: #{reason}"
      ConnectionResult.new(success: false, message: reason)
    end
  rescue Net::LDAP::Error, SystemCallError, OpenSSL::SSL::SSLError => e
    Rails.logger.info "Connection to LDAP server #{host} failed: #{e.message}"
    ConnectionResult.new(success: false, message: e.message)
  end

  private

  def customer_ca
    OpenSSL::X509::Certificate.new(ca_certificate.to_s)
  end

  def customer_ca_is_a_certificate
    customer_ca
  rescue OpenSSL::X509::CertificateError
    errors.add(:ca_certificate, :invalid)
  end

  # use_ssl is what transport says; a client that sets only use_ssl (API clients before 3.16.0)
  # gets its old meaning: true = LDAPS without verification.
  def align_transport_and_use_ssl
    if will_save_change_to_use_ssl? && !will_save_change_to_transport?
      self.transport = use_ssl ? "ldaps_unverified" : "plain"
    end
    self.use_ssl = transport.to_s.start_with?("ldaps")
  end

  # The same directory twice (host in any letter case, same base DN) is one server (AUTH-072).
  def host_and_base_dn_unique_in_any_case
    twin = self.class.unscoped.where("lower(host) = ?", host.to_s.downcase).where(base_dn: base_dn).where.not(id: id)
    errors.add(:host, :taken) if twin.exists?
  end

  # Destroying the users here used to strip their roles even when the destroy was refused: a
  # User's dependents are destroyed before any later before_destroy guard aborts, and the
  # abort's rollback is swallowed inside this record's own transaction, so it never undid them.
  def turn_users_into_local_users
    User.where(auth_source: "ldap #{id}").update_all(auth_source: "local", updated_at: Time.current)
  end
end
