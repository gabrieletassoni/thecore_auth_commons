# frozen_string_literal: true

require 'test_helper'
require 'rake'

# The thecore:db:* tasks (lib/tasks/thecore_auth_commons_tasks.rake), run by the installers'
# entrypoints: the database tasks they chain are replaced by recorders.
class ThecoreDbTasksTest < ActiveSupport::TestCase
  RECORDED = %w[db:create db:migrate db:drop db:seed].freeze

  setup do
    Rails.application.load_tasks if Rake::Task.tasks.empty?
    @calls = []
    @saved = RECORDED.index_with { |name| Rake::Task[name].actions.dup }
    RECORDED.each do |name|
      Rake::Task[name].clear_actions
      Rake::Task[name].enhance { @calls << name }
    end
    @engines = Rails::Engine.subclasses
    calls = @calls
    @engines.each { |engine| engine.define_singleton_method(:load_seed) { calls << "seeds of #{name}" } }
  end

  teardown do
    @saved.each do |name, actions|
      Rake::Task[name].clear_actions
      actions.each { |action| Rake::Task[name].enhance(&action) }
    end
    @engines.each { |engine| engine.singleton_class.remove_method(:load_seed) }
    Rake::Task.tasks.each(&:reenable)
  end

  def run_task(name)
    Rake::Task.tasks.each(&:reenable)
    Rake::Task[name].invoke
  end

  def engine_seeds = @engines.map { |engine| "seeds of #{engine.name}" }

  test "AUTH-028 thecore:db:seed loads every engine's seeds in order, then db:seed" do
    run_task 'thecore:db:seed'

    assert_equal engine_seeds + ['db:seed'], @calls
    assert_operator engine_seeds.index('seeds of ThecoreSettings::Engine'), :<, engine_seeds.index('seeds of ThecoreAuthCommons::Engine')
  end

  test 'AUTH-028 thecore:db:init and thecore:db:update create, migrate and seed' do
    %w[thecore:db:init thecore:db:update].each do |task|
      @calls.clear
      run_task task

      assert_equal %w[db:create db:migrate] + engine_seeds + ['db:seed'], @calls, task
    end
  end

  test 'AUTH-028 thecore:db:reset drops, then inits' do
    run_task 'thecore:db:reset'

    assert_equal %w[db:drop db:create db:migrate] + engine_seeds + ['db:seed'], @calls
  end
end
