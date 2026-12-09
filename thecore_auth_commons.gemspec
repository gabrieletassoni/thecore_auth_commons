$:.push File.expand_path("lib", __dir__)

require_relative "lib/thecore_auth_commons/version"

Gem::Specification.new do |spec|
  spec.name        = "thecore_auth_commons"
  spec.version     = ThecoreAuthCommons::VERSION
  spec.authors     = ["Gabriele Tassoni"]
  spec.email       = ["g.tassoni@bancolini.com"]
  spec.homepage    = "https://github.com/gabrieletassoni/thecore_auth_commons"
  spec.summary     = "Common Auth methods and models to be used in thecore components."
  spec.description = "Provides common User and Role models to attach Authentication and Authorization via your preferred gem."
  spec.license     = "MIT"
  
  # Prevent pushing this gem to RubyGems.org. To allow pushes either set the "allowed_push_host"
  # to allow pushing to a single host or delete this section to allow pushing to any host.
  spec.metadata["allowed_push_host"] = "https://rubygems.org"

  spec.metadata["homepage_uri"] = spec.homepage
  spec.metadata["source_code_uri"] = "https://github.com/gabrieletassoni/thecore_auth_commons"
  spec.metadata["changelog_uri"] = "https://github.com/gabrieletassoni/thecore_auth_commons/blob/master/CHANGELOG.md"

  spec.files = Dir.chdir(File.expand_path(__dir__)) do
    Dir["{app,config,db,lib}/**/*", "LICENSE", "Rakefile", "README.md"]
  end

  # The Rails line of the ATOM CI line atom-ci/v3 (thecore ADR 0012): the only line this gem is
  # tested on. The upper bound stays because ATOMs commit no Gemfile.lock.
  spec.add_dependency "rails", ">= 8.1", "< 8.2"
  spec.add_dependency "net-ldap"
  # Authentication
  spec.add_dependency 'omniauth', '~> 2.1'
  spec.add_dependency 'omniauth-google-oauth2', "~> 1.2"
  spec.add_dependency 'omniauth-entra-id', "~> 3.0"
  
  # https://github.com/heartcombo/devise
  spec.add_dependency 'devise', '>= 5.0.4', '< 6' # 5.0.4: CVE-2026-40295 (Timeoutable open redirect)
  # OtpChallenge's has_secure_password (#13): required directly, not only through Devise.
  spec.add_dependency 'bcrypt', '~> 3.1'
  # Authorization
  # https://github.com/CanCanCommunity/cancancan
  spec.add_dependency 'cancancan', '~> 3.4'
  # Pagination
  # https://github.com/kaminari/kaminari
  spec.add_dependency 'kaminari', "~> 1.2"

  # https://github.com/nulldb/nulldb
  spec.add_dependency 'activerecord-nulldb-adapter', '~> 1.0'
  
  spec.add_dependency "thecore_settings", "~> 3.1" # 3.1.0: write-only Secret settings
  # Queue names (ThecoreBackgroundJobs.queue_name) for BackgroundLdapImportJob; no cycle: it depends
  # only on solid_queue, mission_control-jobs, thecore_settings and redis-client.
  spec.add_dependency "thecore_background_jobs", "~> 3.2"
end
