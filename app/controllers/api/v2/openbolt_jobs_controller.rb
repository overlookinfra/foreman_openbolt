# frozen_string_literal: true

module Api
  module V2
    class OpenboltJobsController < Api::V2::OpenboltBaseController
      before_action :load_task_job, only: [:job_status, :job_result]

      resource_description do
        resource_id 'openbolt_jobs'
        api_version 'v2'
        api_base_url '/api/v2/openbolt'
      end

      def resource_class
        ForemanOpenbolt::TaskJob
      end

      def_param_group :job do
        property :job_id, String, desc: N_('Proxy-issued job ID')
        property :kind, %w[task], desc: N_("Job kind. Currently always 'task', and will include 'plan' at a later date.")
        property :status, ForemanOpenbolt::TaskJob::STATUSES, desc: N_('Status of the job')
        property :submitted_at, Time, desc: N_('When the job was submitted to the proxy')
        property :completed_at, Time, allow_nil: true, desc: N_('When the job completed. Empty while the job is running.')
        property :duration, Float, allow_nil: true, desc: N_('Job duration in seconds. Empty while the job is running.')
        property :name, String, desc: N_('Name of the launched Bolt task (or later, plan)')
        property :description, String, allow_nil: true, desc: N_('Description of the launched Bolt task (or later, plan)')
        property :parameters, Hash, desc: N_('Parameters the job was launched with')
        property :targets, Array, of: String, desc: N_('Target hosts the job was launched against for tasks')
        property :host_groups, Array, of: String, desc: N_('Host groups the job was launched against')
        property :smart_proxy, Hash, desc: N_('Smart proxy that executed the job') do
          property :id, Integer, desc: N_('Smart proxy ID')
          property :name, String, desc: N_('Smart proxy name')
        end
      end

      api :GET, '/jobs', N_('List of OpenBolt jobs recorded in Foreman')
      param_group :pagination, Api::V2::BaseController
      returns code: 200, desc: N_('Paginated list of jobs') do
        property :total, Integer, desc: N_('Total number of recorded jobs')
        property :page, Integer, desc: N_('Current page number')
        property :per_page, Integer, desc: N_('Number of jobs per page')
        property :results, Array, desc: N_('Job objects for the requested page') do
          param_group :job, ::Api::V2::OpenboltJobsController
        end
      end
      def jobs
        paginated = paginated_task_jobs(per_page_param: params[:per_page], page: params[:page])

        render json: {
          total: paginated.total_entries,
          page: paginated.current_page,
          per_page: paginated.per_page,
          results: paginated.map { |job| task_job_status(job) },
        }
      end

      api :GET, '/jobs/:job_id/status', N_('Get the current status of an OpenBolt job')
      param :job_id, :identifier, required: true, desc: N_('Proxy-issued job ID returned by /launch/task')
      returns :job, code: 200, desc: N_('Current status of the job')
      def job_status
        render json: task_job_status(@task_job)
      end

      api :GET, '/jobs/:job_id/result',
        N_('Get the full result (command, OpenBolt result value, log) of a completed OpenBolt job')
      param :job_id, :identifier, required: true, desc: N_('Proxy-issued job ID returned by /launch/task')
      returns code: 200, desc: N_('Full result of the job') do
        property :kind, %w[task], desc: N_("Job kind. Currently always 'task', and will include 'plan' at a later date.")
        property :status, ForemanOpenbolt::TaskJob::STATUSES, desc: N_('Status of the job')
        property :command, String, allow_nil: true,
          desc: N_('The OpenBolt command the proxy ran, with sensitive option values scrubbed. ' \
                   'Empty until the proxy reports the first status update.')
        property :value, [Hash, String], allow_nil: true,
          desc: N_('Run result as produced by the OpenBolt CLI, passed through unmodified. ' \
                   'Its layout depends on the job kind and the OpenBolt Result format. ' \
                   'On failure or exception, this may instead be a plain string holding the raw output.')
        property :log, String, allow_nil: true, desc: N_('Output log of the run')
      end
      def job_result
        render json: task_job_result(@task_job)
      end

      private

      def load_task_job
        job_id = params[:job_id]
        if job_id.blank?
          render_json_error('Job ID is required', :bad_request)
          return
        end
        @task_job = ForemanOpenbolt::TaskJob.find_by(job_id: job_id)
        logger.debug { "TaskJob lookup #{job_id.inspect}: #{@task_job ? @task_job.status : 'not found'}" }
        return if @task_job
        render_json_error("Job #{job_id} not found", :not_found)
      end

      def task_job_status(task_job)
        {
          job_id: task_job.job_id,
          kind: task_job.kind,
          status: task_job.status,
          submitted_at: task_job.submitted_at,
          completed_at: task_job.completed_at,
          duration: task_job.duration,
          name: task_job.task_name,
          description: task_job.task_description,
          parameters: task_job.task_parameters,
          targets: task_job.targets,
          host_groups: task_job.host_groups,
          smart_proxy: {
            id: task_job.smart_proxy_id,
            name: task_job.smart_proxy&.name || '(unknown)',
          },
        }
      end

      def task_job_result(task_job)
        {
          kind: task_job.kind,
          status: task_job.status,
          command: task_job.command,
          value: task_job.result,
          log: task_job.log,
        }
      end

      def paginated_task_jobs(per_page_param:, page:)
        page = [page.to_i, 1].max
        per_page = if per_page_param == 'all'
                     [ForemanOpenbolt::TaskJob.count, 1].max
                   elsif per_page_param.present?
                     per_page_param.to_i.clamp(1, 100)
                   else
                     20
                   end
        ForemanOpenbolt::TaskJob.includes(:smart_proxy).recent.paginate(page: page, per_page: per_page)
      end
    end
  end
end
