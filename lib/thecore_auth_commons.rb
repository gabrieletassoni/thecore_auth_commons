require "devise"
require "cancancan"
require "kaminari"
# activerecord-nulldb-adapter reaches into ActiveRecord::ConnectionAdapters internals
# (e.g. SqlTypeMetadata::Deduplicable) that aren't necessarily loaded yet under a bare,
# non-Rails-booted `require` chain (e.g. model_driven_api's plain minitest path) — make sure
# ActiveRecord itself is fully loaded first.
require "active_record"
require "activerecord-nulldb-adapter"
require "thecore_settings"
require "thecore_background_jobs"
require "net/ldap"
require "omniauth"
require "omniauth-google-oauth2"
require "omniauth-entra-id"

require "thecore_auth_commons/login_failure_counts"
require "thecore_auth_commons/login_failure_throttle"
require "thecore_auth_commons/load_routes_before_warden"
require "thecore_auth_commons/engine"

require "thecore/seed"

module ThecoreAuthCommons
  # Raised by the LDAP import when every server failed (AUTH-083): the job ends in error.
  class LdapImportFailed < StandardError; end

  # The host's rule for who may receive an email OTP (OtpChallenge, #13): a lambda taking
  # `email:` and the request context as keywords, returning the subject or nil. Nil (the default)
  # issues no code to anyone.
  mattr_accessor :otp_eligibility

  # How many OTP codes one email may be issued within otp_request_window (OtpChallenge, #13): the
  # next request raises OtpChallenge::RequestsExceeded. Only issued codes count (an email the
  # eligibility rule refuses counts nothing); nil or 0 turns the limit off.
  mattr_accessor :otp_request_limit, default: 3
  mattr_accessor :otp_request_window, default: 30.minutes

  # User attributes that never become self-editable (AUTH-098): privileges, identity and the columns
  # Devise, LDAP and OAuth own. A name with password, token or secret in it is refused as well.
  PROTECTED_USER_ATTRIBUTES = %w[
    id email admin locked roles role_ids role_users encrypted_password reset_password_token
    reset_password_sent_at remember_created_at failed_attempts unlock_token locked_at auth_source
    admin_granted_by_ldap locked_by_ldap oauth_provider oauth_uid sign_in_count current_sign_in_at
    last_sign_in_at current_sign_in_ip last_sign_in_ip lock_version created_at updated_at
  ].freeze

  # The User attributes any signed-in user may change on their own record (AUTH-098, #57), empty by
  # default: then nobody but an admin updates a User, as before. Register them with allow_self_edit
  # (e.g. a SPOT ATOM's initializer: `ThecoreAuthCommons.allow_self_edit(:plant_id)`). The rule is
  # attribute-level (`can :update, User, attrs, id: user.id`): the JSON API enforces it per changed
  # attribute from model_driven_api 3.26.0 (MDA-141), so a host takes both together.
  mattr_accessor :self_editable_user_attributes, default: []

  def self.allow_self_edit(*attributes)
    names = attributes.flatten.map(&:to_s)
    refused = names.select { |name| PROTECTED_USER_ATTRIBUTES.include?(name) || name.match?(/password|token|secret/i) }
    raise ArgumentError, "#{refused.join(', ')} cannot be self-editable" if refused.any?

    self.self_editable_user_attributes = (self_editable_user_attributes + names).uniq
  end

  # How LdapServer#admin_password is encrypted (AUTH-079): with the host's Active Record encryption
  # keys when it has them, else with a key derived from SECRET_KEY_BASE for this attribute only (no
  # new configuration on any host). A changed SECRET_KEY_BASE makes the stored password unreadable.
  def self.admin_password_encryption
    return {} if ActiveRecord::Encryption.config.has_primary_key?

    # Derived explicitly from SECRET_KEY_BASE (PBKDF2-SHA256, 1000 iterations), never through
    # Rails.application.key_generator, whose digest follows the app's framework defaults and was not
    # the same in a migration and in a running production process (3.16.2).
    generator = ActiveSupport::KeyGenerator.new(
      Rails.application.secret_key_base, iterations: 1000, hash_digest_class: OpenSSL::Digest::SHA256
    )
    secret = generator.generate_key("thecore_auth_commons/ldap_server/admin_password", 32)
    { key_provider: ActiveRecord::Encryption::KeyProvider.new(ActiveRecord::Encryption::Key.new(secret)) }
  end

  def self.oauth_vars?
    entra_id_vars? || google_oauth2_vars?
  end

  # Entra ID's endpoints open to accounts of any tenant, the last one being `consumers` by its id. The
  # one list of them (AUTH-100).
  SHARED_ENTRA_TENANTS = %w[common organizations consumers 9188040d-6c67-4c5b-b112-36a304b66dad].freeze

  # Whether Entra ID is on: all three variables, and a single tenant (AUTH-100). Everything that offers
  # or registers the provider asks here, or oauth_vars? and oauth_providers, which do.
  def self.entra_id_vars?
    ENV["ENTRA_CLIENT_ID"].present? && ENV["ENTRA_CLIENT_SECRET"].present? && ENV["ENTRA_TENANT_ID"].present? &&
      !shared_entra_tenant?
  end

  def self.shared_entra_tenant?
    SHARED_ENTRA_TENANTS.include?(ENV["ENTRA_TENANT_ID"].to_s.strip.downcase)
  end

  def self.google_oauth2_vars?
    ENV["GOOGLE_CLIENT_ID"].present? && ENV["GOOGLE_CLIENT_SECRET"].present?
  end

  # The OmniAuth settings of every provider the environment configures, by the name it takes in the
  # sign-in paths: { "google" => { strategy:, options: } } (AUTH-099). The one place they are written:
  # config/initializers/omniauth.rb registers them for the Users' sign-in, model_driven_api for the
  # sign-in of its non-User subjects, under a path_prefix of its own.
  def self.oauth_providers
    providers = {}
    providers["microsoft"] = { strategy: :entra_id, options: entra_id_options } if entra_id_vars?
    providers["google"] = { strategy: :google_oauth2, options: google_oauth2_options } if google_oauth2_vars?
    providers
  end

  def self.entra_id_options
    {
      client_id: ENV.fetch("ENTRA_CLIENT_ID"),
      client_secret: ENV.fetch("ENTRA_CLIENT_SECRET"),
      tenant_id: ENV.fetch("ENTRA_TENANT_ID"),
      scope: "openid profile email User.Read",
      response_type: "code",
      # The account is always chosen, never the one left signed in on a shared PC. The strategy reads
      # the prompt only here, unlike Google's.
      authorize_params: { prompt: "select_account" },
      name: "microsoft"
    }
  end
  private_class_method :entra_id_options

  def self.google_oauth2_options
    {
      client_id: ENV.fetch("GOOGLE_CLIENT_ID"),
      client_secret: ENV.fetch("GOOGLE_CLIENT_SECRET"),
      scope: "email,profile",
      prompt: "select_account",
      access_type: "online",
      name: "google"
    }
  end
  private_class_method :google_oauth2_options

  # The user an OAuth sign-in (web and model_driven_api callbacks) belongs to. With the provider's
  # uid: the user linked to provider + uid; else the user with that email (any letter case), linked
  # now unless it is already linked to another uid of the same provider (refused, AUTH-070). An
  # existing user only gets name and surname updated: password, admin and auth_source stay, so a
  # local password keeps working. A new user (random password, auth_source = provider, no admin, no
  # role) is created only for a domain of OAUTH_ALLOWED_DOMAINS; unset, nobody is created (AUTH-071).
  # Without uid (older callers) the email alone decides. nil when refused or not saved.
  def self.check_user(email, name, surname, provider, uid: nil)
    email = email.to_s.strip.downcase
    uid = uid.presence&.to_s
    u = User.find_by(oauth_provider: provider, oauth_uid: uid) if uid
    u ||= oauth_user_by_email(email, provider, uid) or return

    u.name = name if u.respond_to?(:name=)
    u.surname = surname if u.respond_to?(:surname=)
    u.password = u.password_confirmation = generate_secure_password if u.new_record?
    u.save if u.changed?
    u if u.persisted?
  end

  # The user with that email, linked to provider + uid; a new one for an allowed domain; nil when the
  # email is blank, linked to another uid, or of a domain OAuth may not create.
  def self.oauth_user_by_email(email, provider, uid)
    return if email.blank?

    u = User.where("lower(email) = ?", email).order(:id).first
    u ||= User.new(email: email, auth_source: provider) if oauth_domain_allowed?(email)
    return if u.nil? || (uid && u.oauth_provider == provider && u.oauth_uid.present? && u.oauth_uid != uid)

    if uid
      u.oauth_provider = provider
      u.oauth_uid = uid
    end
    u
  end

  # OAUTH_ALLOWED_DOMAINS: comma-separated email domains, any letter case, for which OAuth may
  # create a user (AUTH-071). Read at each sign-in.
  def self.oauth_domain_allowed?(email)
    allowed = ENV["OAUTH_ALLOWED_DOMAINS"].to_s.split(",").map { |domain| domain.strip.downcase }.compact_blank
    allowed.include?(email.split("@").last.to_s)
  end

  INITIAL_ADMIN_PASSWORD_FILE = "admin_initial_password".freeze

  # Crea il primo admin, solo se nel DB non ce n'è nessuno. La password è ADMIN_PASSWORD,
  # oppure una casuale scritta in <storage_dir>/admin_initial_password (0600) e mai nel log.
  # Un file già presente non viene mai sovrascritto: in quel caso l'admin non viene creato.
  # Se il salvataggio fallisce il file viene tolto, così il seed successivo può riprovare.
  def self.seed_first_admin(storage_dir: Rails.root.join("storage"))
    return if User.where(admin: true).exists?

    email = "admin@#{ENV["BASE_DOMAIN"].presence || "example.com"}"
    # AUTH-025 (#19): an existing non-admin user with that email is never taken over
    if User.where(email: email).exists?
      puts "Admin #{email} NON creato: esiste già un utente non admin con questa email. Rendilo admin a mano o cambia BASE_DOMAIN."
      return
    end

    password = ENV["ADMIN_PASSWORD"].presence
    unless password
      generated_password_file = File.join(storage_dir.to_s, INITIAL_ADMIN_PASSWORD_FILE)
      password = generate_secure_password
      begin
        FileUtils.mkdir_p(storage_dir.to_s)
        # EXCL: mai sovrascrivere, anche con backend e worker che lanciano il seed insieme
        File.open(generated_password_file, File::WRONLY | File::CREAT | File::EXCL, 0o600) { |f| f.puts password }
      rescue Errno::EEXIST
        puts "Admin #{email} NON creato: #{generated_password_file} esiste già. Cancellalo e rilancia il seed."
        return
      end
    end

    begin
      u = User.find_or_initialize_by(email: email)
      u.password = u.password_confirmation = password
      u.admin = true
      u.save!(validate: false)
    rescue StandardError
      File.delete(generated_password_file) if generated_password_file
      raise
    end
    puts(generated_password_file ? "Admin #{email} creato: password in #{generated_password_file}" : "Admin #{email} creato con la password di ADMIN_PASSWORD")
  end

  # rake ldap:sync_users and BackgroundLdapImportJob (AUTH-081): see Ldap::Importer.
  def self.import_ldap_users_task
    Ldap::Importer.new.run
  end

  def self.align_user(email, entry, server)
    # Stripped and downcased, found in any letter case: never a second user for one email (AUTH-052)
    email = email.to_s.strip.downcase
    return if email.blank? # never a user without an email (AUTH-056)

    user = User.where("lower(email) = ?", email).order(:id).first || User.new(email: email)
    user.auth_source = "ldap #{server.id}"

    # Password don't need to be changed, just created, otherwise it will invalidate the current user session if it's logged in
    user.password = user.password_confirmation = ThecoreAuthCommons.generate_secure_password if user.new_record?

    # Eventuale mapping LDAP -> campi User
    user.name = entry[server.name]&.first if user.respond_to?(:name) && server.name.present?
    user.surname = entry[server.surname]&.first if user.respond_to?(:surname) && server.surname.present?
    user.phone = entry[server.phone]&.first if user.respond_to?(:phone) && server.phone.present?
    user.code = entry[server.code]&.first if user.respond_to?(:code) && server.code.present?

    groups = Array(entry[:memberOf]).map { |group| group.split(",").first.split("=").last }
    sync_ldap_admin(user, groups.intersect?(LDAP_ADMIN_GROUPS))
    unless user.save(validate: false)
      Rails.logger.warn("LDAP: user #{user.id || "(new)"} not saved: #{user.errors.full_messages.join(", ")}")
    end
    sync_ldap_roles(user, groups, server) if user.persisted?
    user
  end

  # Membership of any of these makes an LDAP user admin (AUTH-054).
  LDAP_ADMIN_GROUPS = ["Administrators", "Domain Admins", "Schema Admins", "Enterprise Admins", "admins", "administrators"].freeze

  # Admin follows the admin groups, but only an admin flag LDAP gave (admin_granted_by_ldap) is ever
  # taken back, and never from the last admin (AUTH-096, #34).
  def self.sync_ldap_admin(user, in_admin_group)
    if in_admin_group
      user.admin_granted_by_ldap = true unless user.admin?
      user.admin = true
    elsif user.admin? && user.admin_granted_by_ldap?
      if User.where(admin: true).where.not(id: user.id).exists?
        user.admin = false
        user.admin_granted_by_ldap = false
      else
        Rails.logger.warn("LDAP: user #{user.id} keeps admin: it is the last admin")
      end
    end
  end

  # Each group is a role (found in any letter case, AUTH-055, else created) linked to the user; the
  # links this server made (role_users.ldap_server_id) for groups the user left go; links made by
  # hand, or before LDAP managed them, are never touched (AUTH-095, #34).
  def self.sync_ldap_roles(user, groups, server)
    roles = groups.map { |name| Role.where("lower(name) = ?", name.downcase).order(:id).first || Role.create!(name: name) }.uniq
    linked = user.role_users.pluck(:role_id)
    (roles.map(&:id) - linked).each { |role_id| RoleUser.create!(user: user, role_id: role_id, ldap_server_id: server.id) }
    user.role_users.where(ldap_server_id: server.id).where.not(role_id: roles.map(&:id)).destroy_all
    user.roles.reset
  end

  def self.generate_secure_password(length = 20)
    raise ArgumentError, "Length must be at least 4" if length < 4

    # Caratteri da cui attingere
    lowercase = ("a".."z").to_a
    uppercase = ("A".."Z").to_a
    numbers = ("0".."9").to_a
    symbols = ["!", "@", "#", "$", "%", "&", "*", "?", "-", "_", "+", "="]

    # Obbliga almeno un carattere da ogni gruppo
    password = [
      lowercase.sample(random: SecureRandom),
      uppercase.sample(random: SecureRandom),
      numbers.sample(random: SecureRandom),
      symbols.sample(random: SecureRandom),
    ]

    # Caratteri restanti scelti a caso tra tutti
    all_characters = lowercase + uppercase + numbers + symbols
    (length - 4).times { password << all_characters.sample(random: SecureRandom) }

    # Mischia per evitare ordine prevedibile
    password.shuffle(random: SecureRandom).join
  end
end
