# Configure Rails Environment
ENV["RAILS_ENV"] = "test"
# thecore_background_jobs' first-boot Redis import runs at boot whenever REDIS_URL is set, and the
# devcontainer points it at the host's development Redis: the suite never sees it (no Redis on the
# ATOM CI line).
ENV.delete("REDIS_URL")

require_relative "../test/dummy/config/environment"
# PostgreSQL only. The database (THECORE_AUTH_COMMONS_TEST_DB, default thecore_auth_commons_test)
# is created when missing and migrated with every migration the app sees: this engine's and those of
# the engines it depends on. No schema.rb: each run builds it from the migrations.
ActiveRecord::Migration.verbose = false
begin
  ActiveRecord::Base.with_connection(&:verify!)
rescue ActiveRecord::NoDatabaseError
  ActiveRecord::Tasks::DatabaseTasks.create(ActiveRecord::Base.connection_db_config)
end
ActiveRecord::MigrationContext.new(Rails.application.paths["db/migrate"].to_a).migrate

require "rails/test_help"
require_relative "support/junit_report"
