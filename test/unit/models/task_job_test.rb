# frozen_string_literal: true

require 'test_plugin_helper'

class TaskJobTest < ForemanOpenbolt::PluginTestCase
  context 'status helpers' do
    test 'completed? returns true for completed statuses' do
      ForemanOpenbolt::TaskJob::COMPLETED_STATUSES.each do |status|
        job = FactoryBot.build(:task_job, status: status)

        assert_predicate job, :completed?, "Expected completed? to be true for status '#{status}'"
      end
    end

    test 'completed? returns false for running statuses' do
      ForemanOpenbolt::TaskJob::RUNNING_STATUSES.each do |status|
        job = FactoryBot.build(:task_job, status: status)

        assert_not job.completed?, "Expected completed? to be false for status '#{status}'"
      end
    end
  end

  context 'duration' do
    # submitted_at could be nil for old rows that predate the column
    test 'returns nil when submitted_at is nil' do
      job = FactoryBot.build(:task_job, submitted_at: nil)

      assert_nil job.duration
    end

    test 'returns nil when completed_at is nil' do
      job = FactoryBot.build(:task_job, completed_at: nil)

      assert_nil job.duration
    end

    test 'returns difference in seconds when both timestamps present' do
      submitted = Time.current
      completed = submitted + 45.seconds
      job = FactoryBot.build(:task_job, submitted_at: submitted, completed_at: completed)

      assert_in_delta 45.0, job.duration, 0.1
    end
  end

  context 'validations' do
    test 'valid with all required attributes' do
      job = FactoryBot.build(:task_job)

      assert_predicate job, :valid?
    end

    test 'invalid without task_name' do
      job = FactoryBot.build(:task_job, task_name: nil)

      assert_not job.valid?
      assert_includes job.errors[:task_name], "can't be blank"
    end

    test 'invalid without job_id' do
      job = FactoryBot.build(:task_job, job_id: nil)

      assert_not job.valid?
      assert_includes job.errors[:job_id], "can't be blank"
    end

    test 'invalid with duplicate job_id' do
      FactoryBot.create(:task_job, job_id: 'unique-id')
      duplicate = FactoryBot.build(:task_job, job_id: 'unique-id')

      assert_not duplicate.valid?
      assert_includes duplicate.errors[:job_id], 'has already been taken'
    end

    test 'invalid with unknown status' do
      job = FactoryBot.build(:task_job, status: 'unknown')

      assert_not job.valid?
      assert_includes job.errors[:status], 'is not included in the list'
    end

    test 'invalid without targets' do
      job = FactoryBot.build(:task_job, targets: nil)

      assert_not job.valid?
      assert_includes job.errors[:targets], "can't be blank"
    end
  end

  context 'scopes' do
    test 'recent scope orders by submitted_at' do
      4.times { FactoryBot.create(:task_job) }
      results = ForemanOpenbolt::TaskJob.recent
      submitted_times = results.map(&:submitted_at)

      assert_equal submitted_times, submitted_times.sort.reverse
    end
  end

  context 'callbacks' do
    test 'set_completed_at sets completed_at when status changes to completed' do
      job = FactoryBot.create(:task_job, status: 'running')

      assert_nil job.completed_at

      job.update!(status: 'success')

      assert_not_nil job.completed_at
    end

    test 'set_completed_at does not set completed_at when status stays running' do
      job = FactoryBot.create(:task_job, status: 'running')
      job.update!(task_name: 'different::task')

      assert_nil job.completed_at
    end
  end

  context 'create_from_execution!' do
    test 'creates a task job with the correct attributes' do
      proxy = FactoryBot.create(:smart_proxy)
      job = ForemanOpenbolt::TaskJob.create_from_execution!(
        proxy: proxy,
        task_name: 'mymod::mytask',
        task_description: 'Restart a service',
        targets: ['web1.example.com'],
        host_groups: ['webservers', 'nginx'],
        job_id: 'exec-123',
        parameters: { 'service' => 'nginx' },
        options: { 'transport' => 'ssh' }
      )

      assert_equal 'exec-123', job.job_id
      assert_equal proxy, job.smart_proxy
      assert_equal 'mymod::mytask', job.task_name
      assert_equal 'Restart a service', job.task_description
      assert_equal ['web1.example.com'], job.targets
      assert_equal ['webservers', 'nginx'], job.host_groups
      assert_equal({ 'service' => 'nginx' }, job.task_parameters)
      assert_equal({ 'transport' => 'ssh' }, job.openbolt_options)
      assert_equal 'pending', job.status
      assert_not_nil job.submitted_at
    end
  end

  context 'update_from_proxy_result!' do
    setup do
      @job = FactoryBot.create(:task_job, status: 'running')
    end

    test 'updates status, command, result, and log from proxy result' do
      @job.update_from_proxy_result!({
        'status' => 'success',
        'command' => 'bolt task run mymod::install',
        'value' => { 'items' => [{ 'status' => 'success' }] },
        'log' => 'Task completed successfully',
      })

      @job.reload

      assert_equal 'success', @job.status
      assert_equal 'bolt task run mymod::install', @job.command
      assert_equal({ 'items' => [{ 'status' => 'success' }] }, @job.result)
      assert_equal 'Task completed successfully', @job.log
    end

    test 'skips update for blank proxy result' do
      original_status = @job.status
      @job.update_from_proxy_result!(nil)

      assert_equal original_status, @job.reload.status
    end

    test 'skips update for empty hash' do
      original_status = @job.status
      @job.update_from_proxy_result!({})

      assert_equal original_status, @job.reload.status
    end

    test 'only updates fields present in the result' do
      @job.update_from_proxy_result!({ 'status' => 'failure' })
      @job.reload

      assert_equal 'failure', @job.status
      assert_nil @job.command
      assert_nil @job.result
    end

    test 'sets result to nil when key is present with nil value' do
      @job.update!(result: { 'items' => [{ 'status' => 'success' }] })
      @job.update_from_proxy_result!({ 'status' => 'success', 'value' => nil })
      @job.reload

      assert_nil @job.result
    end
  end
end
