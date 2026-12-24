# frozen_string_literal: true

module ForemanOpenbolt
  module Tasks
    extend ActiveSupport::Concern
    include ForemanOpenbolt::Common

    included do
      before_action :load_smart_proxy, only: [:tasks, :reload_tasks, :task_options, :launch_task]
      before_action :load_openbolt_api, only: [:tasks, :reload_tasks, :task_options, :launch_task]
    end

    # Shared by the API and UI controllers. The API controller wraps each
    # action with super so it can attach apipie docs.
    def tasks
      render json: @openbolt_api.tasks
    end

    def reload_tasks
      render json: @openbolt_api.reload_tasks
    end

    def task_options
      render json: ForemanOpenbolt::OptionDefaults.add_to(@openbolt_api.openbolt_options)
    end

    def launch_task
      job_id = ForemanOpenbolt::JobLauncher.new(
        smart_proxy: @smart_proxy,
        openbolt_api: @openbolt_api,
        task_name: params[:task_name],
        targets: params[:targets],
        host_groups: params[:host_groups] || '',
        parameters: params[:parameters] || {},
        options: params[:options] || {}
      ).launch
      render json: { job_id: job_id, kind: 'task' }, status: :created
    end
  end
end
