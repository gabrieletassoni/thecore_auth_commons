source "https://rubygems.org"

# Runtime dependencies (Rails included) live only in thecore_auth_commons.gemspec (thecore ADR 0012):
# the Dummy app (test/dummy) declares only this ATOM, so a missing one shows up as a gemspec bug.
gemspec

# Dev/test only. The suite runs on PostgreSQL, never SQLite, and never on a real Redis.
gem "pg", "~> 1.1"
# Rails' test runner breaks on minitest 6.
gem "minitest", "~> 5.25"
# JUnit XML report in CI (test/support/junit_report.rb, only when JUNIT_REPORT_DIR is set).
gem "minitest-reporters", "~> 1.8"

# Host contract the Dummy app stands in for (docs/BEHAVIOUR_INVENTORY.md, Optional integrations):
# the host's asset pipeline, which thecore_background_jobs' jobs monitor (Mission Control - Jobs)
# configures when the Dummy app boots (the hosts run Sprockets for RailsAdmin).
gem "sprockets-rails", "~> 3.5"
