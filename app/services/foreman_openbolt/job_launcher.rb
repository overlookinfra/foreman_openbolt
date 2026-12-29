# frozen_string_literal: true

require 'foreman/logging'

module ForemanOpenbolt
  class JobLauncher
    class LaunchError < StandardError; end

    # The proxy accepted the task but Foreman could not record or track it.
    class PartialLaunchError < StandardError; end

    def initialize(smart_proxy:, openbolt_api:, task_name:, targets:, host_groups:, parameters:, options:)
      @smart_proxy = smart_proxy
      @openbolt_api = openbolt_api
      @task_name = task_name.to_s.strip
      @targets = targets.to_s.strip
      @host_groups = host_groups.to_s.strip
      @parameters = parameters
      @options = options
    end

    # Submits a task to the proxy, saves the TaskJob, and schedules polling.
    # Returns the proxy-issued job id. Failures after the proxy accepts the
    # launch raise PartialLaunchError. The proxy job keeps running and there
    # is no proxy-side cancel hook right now, so we only surface the failure.
    def launch
      raise LaunchError, 'Task name and targets cannot be empty' if @task_name.empty? || @targets.empty?

      merged_options = ForemanOpenbolt::OptionDefaults.merge_encrypted(@options)

      Rails.logger.info { "Launching OpenBolt task '#{@task_name}' on targets '#{@targets}' via proxy #{@smart_proxy.name}" }

      response = @openbolt_api.launch_task(
        name: @task_name,
        targets: @targets,
        parameters: @parameters,
        options: merged_options
      )
      Rails.logger.debug { "Task execution response: #{response.inspect}" }

      if response['error']
        error_detail = response['error'].is_a?(Hash) ? response['error']['message'] : response['error']
        raise LaunchError, "Task execution failed: #{error_detail}"
      end
      raise LaunchError, 'Task execution failed: No job ID returned' unless response['id']

      # The proxy is now running the task so any failures below are partial state.
      job_id = response['id']
      metadata = fetch_metadata(job_id)
      task_job = create_task_job(job_id, metadata, merged_options)
      schedule_polling(task_job)

      job_id
    end

    private

    # Metadata is optional and a fetch failure should not abort a running job.
    def fetch_metadata(job_id)
      fetched = @openbolt_api.tasks[@task_name]
      if fetched.nil?
        Rails.logger.warn(
          "Proxy accepted launch of '#{@task_name}' (job #{job_id}) but " \
          "the task is not in the proxy's task list. Description will be empty."
        )
      end
      fetched || {}
    rescue StandardError => e
      Rails.logger.warn(
        "Could not fetch task metadata for #{@task_name} after launching " \
        "job #{job_id}: #{e.class}: #{e.message}. Proceeding without description."
      )
      {}
    end

    def create_task_job(job_id, metadata, merged_options)
      ForemanOpenbolt::TaskJob.create_from_execution!(
        proxy: @smart_proxy,
        task_name: @task_name,
        task_description: metadata['description'] || '',
        targets: @targets.split(',').map(&:strip),
        host_groups: @host_groups.split(',').map(&:strip),
        parameters: @parameters,
        options: ForemanOpenbolt::OptionDefaults.scrub_for_storage(merged_options),
        job_id: job_id
      )
    rescue StandardError => e
      Foreman::Logging.exception(
        "OpenBolt job #{job_id} launched on proxy #{@smart_proxy.name} " \
        "but the Foreman TaskJob row could not be created",
        e,
        level: :error
      )
      raise PartialLaunchError,
        "Task launched on the proxy (job #{job_id}) but Foreman could not " \
        "record it. The task will run on the proxy unmonitored. Error: #{e.message}"
    end

    def schedule_polling(task_job)
      ForemanTasks.async_task(Actions::ForemanOpenbolt::PollTaskStatus,
        task_job.job_id,
        @smart_proxy.id)
    rescue StandardError => e
      Foreman::Logging.exception(
        "OpenBolt job #{task_job.job_id} launched on proxy #{@smart_proxy.name} " \
        "but PollTaskStatus could not be scheduled",
        e,
        level: :error
      )
      # Capture before update! flips the in-memory status.
      previous_status = task_job.status
      begin
        task_job.update!(status: 'exception')
      rescue StandardError => update_error
        Foreman::Logging.exception(
          "Could not mark TaskJob #{task_job.job_id} as exception after polling-" \
          "schedule failure. Row will remain in '#{previous_status}' state.",
          update_error,
          level: :error
        )
      end
      raise PartialLaunchError,
        "Task launched on the proxy (job #{task_job.job_id}) but background polling " \
        "could not be scheduled. The task will run on the proxy without " \
        "status updates in Foreman. Error: #{e.message}"
    end
  end
end
