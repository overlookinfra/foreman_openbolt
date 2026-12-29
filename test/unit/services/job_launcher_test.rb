# frozen_string_literal: true

require 'test_plugin_helper'

class JobLauncherTest < ForemanOpenbolt::PluginTestCase
  setup do
    @proxy = FactoryBot.create(:smart_proxy)
    tasks = { 'mymod::install' => { 'description' => 'Install a package' } }
    stub_request(:get, "#{@proxy.url}/openbolt/tasks")
      .to_return(status: 200, body: tasks.to_json, headers: { 'Content-Type' => 'application/json' })
    stub_request(:post, "#{@proxy.url}/openbolt/launch/task")
      .to_return(status: 200, body: { 'id' => 'launched-job-1' }.to_json,
        headers: { 'Content-Type' => 'application/json' })
    ForemanTasks.stubs(:async_task)
  end

  def launch(task_name: 'mymod::install', targets: 'host1.example.com')
    ForemanOpenbolt::JobLauncher.new(
      smart_proxy: @proxy,
      openbolt_api: ProxyAPI::Openbolt.new(url: @proxy.url),
      task_name: task_name,
      targets: targets,
      host_groups: '',
      parameters: {},
      options: {}
    ).launch
  end

  context 'launch' do
    test 'raises LaunchError when task_name is only whitespace' do
      error = assert_raises(ForemanOpenbolt::JobLauncher::LaunchError) { launch(task_name: '   ') }

      assert_match(/Task name and targets cannot be empty/, error.message)
    end

    test 'raises LaunchError when targets is only whitespace' do
      error = assert_raises(ForemanOpenbolt::JobLauncher::LaunchError) { launch(targets: '   ') }

      assert_match(/Task name and targets cannot be empty/, error.message)
    end

    test 'raises LaunchError with the error text of the proxy' do
      stub_request(:post, "#{@proxy.url}/openbolt/launch/task")
        .to_return(status: 200, body: { 'error' => { 'message' => 'Task not found' } }.to_json,
          headers: { 'Content-Type' => 'application/json' })

      error = assert_raises(ForemanOpenbolt::JobLauncher::LaunchError) { launch }

      assert_match(/Task execution failed: Task not found/, error.message)
    end

    test 'raises PartialLaunchError with the job ID when polling cannot be scheduled' do
      ForemanTasks.stubs(:async_task).raises(StandardError, 'dynflow down')

      error = assert_raises(ForemanOpenbolt::JobLauncher::PartialLaunchError) { launch }

      assert_match(/launched-job-1/, error.message)
    end

    test 'logs an error when polling cannot be scheduled' do
      ForemanTasks.stubs(:async_task).raises(StandardError, 'dynflow down')
      Foreman::Logging.expects(:exception)
                      .with(regexp_matches(/PollTaskStatus could not be scheduled/), anything, has_entry(level: :error))

      assert_raises(ForemanOpenbolt::JobLauncher::PartialLaunchError) { launch }
    end

    test 'logs an error when the job row cannot be created' do
      ForemanOpenbolt::TaskJob.stubs(:create_from_execution!)
                              .raises(ActiveRecord::RecordInvalid.new(ForemanOpenbolt::TaskJob.new))
      Foreman::Logging.expects(:exception)
                      .with(regexp_matches(/TaskJob row could not be created/), anything, has_entry(level: :error))

      assert_raises(ForemanOpenbolt::JobLauncher::PartialLaunchError) { launch }
    end
  end
end
