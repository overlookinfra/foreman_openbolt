# frozen_string_literal: true

module ForemanOpenbolt
  module OptionDefaults
    ENCRYPTED_PLACEHOLDER = '[Use saved encrypted default]'
    REDACTED_PLACEHOLDER = '*****'

    # The caller sent the encrypted placeholder for an option with no saved setting.
    class MissingEncryptedDefault < StandardError; end

    module_function

    def merge_encrypted(options)
      merged = options.dup
      merged.each do |key, value|
        next unless value == ENCRYPTED_PLACEHOLDER

        saved = Setting["openbolt_#{key}"]
        if saved.nil? || saved.to_s.empty?
          raise MissingEncryptedDefault,
            "No saved value for encrypted option '#{key}'. Configure it on the Foreman Settings page or provide a value."
        end
        merged[key] = saved
      end
      merged
    end

    def scrub_for_storage(options)
      scrubbed = options.dup
      openbolt_settings.select(&:encrypted?).each do |setting|
        option_name = setting.name.sub(/^openbolt_/, '')
        scrubbed[option_name] = REDACTED_PLACEHOLDER if scrubbed.key?(option_name)
      end
      scrubbed
    end

    def add_to(options)
      defaults = {}
      openbolt_settings.each do |setting|
        key = setting.name.sub(/^openbolt_/, '')
        if setting.encrypted?
          defaults[key] = ENCRYPTED_PLACEHOLDER unless setting.value.to_s.empty?
        elsif !setting.value.to_s.empty?
          defaults[key] = setting.value
        end
      end

      result = {}
      options.each do |name, meta|
        result[name] = meta.dup
        result[name]['default'] = defaults[name] if defaults.key?(name)
      end
      result
    end

    def openbolt_settings
      Foreman.settings.category_settings(:openbolt).values
    end
    private_class_method :openbolt_settings
  end
end
