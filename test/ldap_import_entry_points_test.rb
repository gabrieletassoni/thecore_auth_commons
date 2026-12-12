# frozen_string_literal: true

require 'test_helper'
require 'minitest/mock'
require 'rake'

# How the LDAP import starts (AUTH-081): rake ldap:sync_users, BackgroundLdapImportJob, and a
# schedule the seeds create switched off.
class LdapImportEntryPointsTest < ActiveSupport::TestCase
  test 'AUTH-081 the seeds create the schedule setting blank: switched off until an admin sets it' do
    capture_io { load ThecoreAuthCommons::Engine.root.join('db/seeds.rb') }

    row = ThecoreSettings::Setting.find_by(ns: 'schedules', key: 'cron_for_background_ldap_import_job')
    assert_equal '', row&.raw
    assert_equal 'cron_for_background_ldap_import_job',
                 ThecoreBackgroundJobs::Schedules.setting_key('BackgroundLdapImportJob')
  end

  test 'AUTH-081 the job and the rake task run the import' do
    calls = 0
    ThecoreAuthCommons.stub(:import_ldap_users_task, -> { calls += 1 }) do
      BackgroundLdapImportJob.perform_now
      Rails.application.load_tasks if Rake::Task.tasks.empty?
      Rake::Task['ldap:sync_users'].reenable
      Rake::Task['ldap:sync_users'].invoke
    end

    assert_equal 2, calls
  end

  test 'AUTH-081 the job queues on <COMPOSE_PROJECT_NAME>_default, notset_default when unset' do
    previous = ENV.fetch('COMPOSE_PROJECT_NAME', nil)
    ENV['COMPOSE_PROJECT_NAME'] = 'imas'
    assert_equal 'imas_default', BackgroundLdapImportJob.new.queue_name
    ENV.delete('COMPOSE_PROJECT_NAME')
    assert_equal 'notset_default', BackgroundLdapImportJob.new.queue_name
  ensure
    ENV['COMPOSE_PROJECT_NAME'] = previous
  end
end
