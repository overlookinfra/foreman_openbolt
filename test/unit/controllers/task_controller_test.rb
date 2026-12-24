# frozen_string_literal: true

require 'test_plugin_helper'

class TaskControllerTest < ActionController::TestCase
  tests ForemanOpenbolt::TaskController

  setup do
    @routes = ForemanOpenbolt::Engine.routes
  end

  [:page_launch_task, :page_task_execution, :page_task_history].each do |page|
    test "#{page} opens for a user whose only added role is OpenBolt Executor" do
      executor = FactoryBot.create(:user, :with_mail, roles: [Role.find_by!(name: 'OpenBolt Executor')])

      get page, session: set_session_user(executor)

      assert_response :success
    end

    test "#{page} is refused for a user without the permission" do
      unprivileged = FactoryBot.create(:user, :with_mail)

      get page, session: set_session_user(unprivileged)

      assert_response :forbidden
    end
  end
end
