# frozen_string_literal: true

require 'test_plugin_helper'

class OptionDefaultsTest < ForemanOpenbolt::PluginTestCase
  context 'add_to' do
    test 'merges all Choria setting values into their option defaults' do
      values = {
        'choria-task-agent' => 'shell',
        'choria-config-file' => '/etc/choria/client.conf',
        'choria-mcollective-certname' => 'primary.example.com',
        'choria-ssl-ca' => '/etc/choria/ca.pem',
        'choria-ssl-cert' => '/etc/choria/client.pem',
        'choria-ssl-key' => '/etc/choria/client.key',
        'choria-collective' => 'mcollective',
        'choria-puppet-environment' => 'production',
        'choria-rpc-timeout' => 60,
        'choria-task-timeout' => 300,
        'choria-command-timeout' => 120,
        'choria-brokers' => 'broker.example.com:4222',
        'choria-broker-timeout' => 10,
      }
      values.each { |name, value| Setting["openbolt_#{name}"] = value }

      options = ForemanOpenbolt::OptionDefaults.add_to(values.transform_values { { 'type' => 'string' } })

      assert_equal(values, options.transform_values { |meta| meta['default'] })
    end

    test 'keeps the default of the proxy when a setting is an empty string' do
      Setting['openbolt_user'] = ''

      options = ForemanOpenbolt::OptionDefaults.add_to({ 'user' => { 'type' => 'string', 'default' => 'bolt' } })

      assert_equal 'bolt', options['user']['default']
    end

    test 'adds no encrypted placeholder when an encrypted setting is an empty string' do
      Setting['openbolt_password'] = ''

      options = ForemanOpenbolt::OptionDefaults.add_to({ 'password' => { 'type' => 'string', 'sensitive' => true } })

      assert_not options['password'].key?('default')
    end

    test 'adds no default and keeps the default of the proxy when settings have no value' do
      options = ForemanOpenbolt::OptionDefaults.add_to({
        'choria-config-file' => { 'type' => 'string' },
        'choria-broker-timeout' => { 'type' => 'string', 'default' => 30 },
      })

      assert_not options['choria-config-file'].key?('default')
      assert_equal 30, options['choria-broker-timeout']['default']
    end
  end
end
