require "test_helper"

# The Solid Queue worker polls only "<COMPOSE_PROJECT_NAME>_default" ("notset_default" when unset),
# thecore ADR 0017: the queue is chosen at each enqueue, never fixed when the class loads.
class BackgroundLdapImportJobQueueTest < ActiveSupport::TestCase
  test "queues on <COMPOSE_PROJECT_NAME>_default, notset_default when unset" do
    previous = ENV["COMPOSE_PROJECT_NAME"]
    ENV["COMPOSE_PROJECT_NAME"] = "imas"
    assert_equal "imas_default", BackgroundLdapImportJob.new.queue_name
    ENV.delete("COMPOSE_PROJECT_NAME")
    assert_equal "notset_default", BackgroundLdapImportJob.new.queue_name
  ensure
    ENV["COMPOSE_PROJECT_NAME"] = previous
  end
end
