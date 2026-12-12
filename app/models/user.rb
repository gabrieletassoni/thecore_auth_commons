class User < ApplicationRecord
  # Get the minimum password length from the Environemnt or set it to 8
  devise :database_authenticatable, 
    :rememberable, 
    :trackable, 
    :timeoutable,
    :omniauthable,
    :validatable,
    # Devise modules configurations:
    # Omniauthable allows the user to sign in with external providers
    :omniauth_providers => [
      ThecoreAuthCommons.entra_id_vars? && 'microsoft',
      ThecoreAuthCommons.google_oauth2_vars? && 'google'
    ].select(&:itself).compact,
    # Validatable allows the user to validate their email and password
    :password_length => ENV.fetch('MIN_PASSWORD_LENGTH', 8).to_i..128,
    :timeout_in => ENV.fetch('SESSION_TIMEOUT_IN_MINUTES', 31).to_i.minutes


  # REFERENCES
  has_many :role_users, dependent: :destroy, inverse_of: :user
  has_many :roles, through: :role_users, inverse_of: :users
  # VALIDATIONS
  validates :email, uniqueness: { case_sensitive: false }, presence: true, format: { with: /\A([^@\s]+)@((?:[-a-z0-9]+\.)+[a-z]{2,})\Z/i }
  validates :password, presence: true, on: :create
  validates :password_confirmation, presence: true, on: :create
  validate :check_password_and_confirmation_equal
  validates_each :password do |record, attr, value|
    # Password must contain at least one uppercase letter, one lowercase letter, one number, and one special character or be blank
    record.errors.add(attr, I18n.t("validation.errors.password_must_contain_uppercase_lowercase_number_special_character")) unless value.blank? || (value =~ /[A-Z]/ && value =~ /[a-z]/ && value =~ /[0-9]/ && value =~ /[^A-Za-z0-9]/)
  end
  validates_each :admin do |record, attr, value|
    # Don't want admin == false if the current user is the only admin
    record.errors.add(attr, I18n.t("validation.errors.cannot_unadmin_last_admin")) if record.admin_changed? && record.admin_was == true && User.where(admin: true).count == 1
  end
  validates_each :locked do |record, attr, value|
    # Somebody must be able to administer: the last unlocked admin is never locked (AUTH-044).
    record.errors.add(attr, I18n.t("validation.errors.cannot_lock_last_admin")) if record.locked_changed? && value && record.admin? && !User.where(admin: true, locked: false).where.not(id: record.id).exists?
  end
  # Nor is the last admin destroyed (AUTH-045); prepend: before the roles (dependent: :destroy) go.
  before_destroy :keep_the_last_admin, prepend: true
  
  # Devise asks this at every login (local, LDAP, OAuth) and at every request of an open session:
  # a locked user is signed out and refused. Every other way to authenticate must ask it too
  # (private ticket 6051).
  def active_for_authentication?
    super && !locked?
  end

  # The refusal reads like a wrong password, so it doesn't reveal that the account exists. Not
  # Devise's :locked key: hosts and devise-i18n translate it as "Your account is locked."
  def inactive_message
    locked? ? :user_locked : super
  end

  def display_name
    email
  end
  
  # True when the user has a Role with that name, String or Symbol, in any letter case: Role names
  # are unique in any case (#14).
  def has_role? role
    roles.any? { |r| r.name.casecmp?(role.to_s) }
  end
  
  def authenticate password
    self&.valid_password?(password) ? self : nil
  end

  private

  def keep_the_last_admin
    return unless admin? && !User.where(admin: true).where.not(id: id).exists?

    errors.add(:base, I18n.t("validation.errors.cannot_delete_last_admin"))
    throw :abort
  end

  # Validation callback: lifecycle, not API (private ticket 6314). It speaks only where nothing else
  # does: Rails reports a different confirmation, the create-time presence check a missing one, so
  # here only a password changed on an existing user without any confirmation (AUTH-057).
  def check_password_and_confirmation_equal
    return if password.nil? || !password_confirmation.nil? || new_record?

    errors.add(:password, I18n.t("validation.errors.password_and_confirm_must_be_the_same"))
  end
end
