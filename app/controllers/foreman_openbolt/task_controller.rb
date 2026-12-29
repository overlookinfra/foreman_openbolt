# frozen_string_literal: true

module ForemanOpenbolt
  class TaskController < ApplicationController
    # React-rendered pages
    def page_launch_task
      render 'foreman_openbolt/react_page'
    end

    def page_task_execution
      render 'foreman_openbolt/react_page'
    end

    def page_task_history
      render 'foreman_openbolt/react_page'
    end
  end
end
