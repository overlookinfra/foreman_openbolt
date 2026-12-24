# frozen_string_literal: true

require 'foreman/logging'
require 'proxy_api/openbolt'

module ForemanOpenbolt
  module Common
    extend ActiveSupport::Concern

    class LaunchError < StandardError; end

    # The proxy accepted the task but Foreman could not record or track it.
    class PartialLaunchError < StandardError; end

    included do
      rescue_from ForemanOpenbolt::Common::LaunchError do |error|
        logger.warn("OpenBolt #{openbolt_surface} launch failed: #{error.class}: #{error.message}")
        render_json_error(error.message, :bad_request)
      end

      rescue_from ForemanOpenbolt::Common::PartialLaunchError do |error|
        Foreman::Logging.exception("OpenBolt #{openbolt_surface} partial launch failure: #{error.message}", error)
        render_json_error(error.message, :internal_server_error)
      end

      rescue_from ProxyAPI::ProxyException do |error|
        Foreman::Logging.exception("OpenBolt #{openbolt_surface} proxy call failed", error)
        render_json_error("Smart Proxy error: #{error.message}", :bad_gateway)
      end

      rescue_from ForemanOpenbolt::OptionDefaults::MissingEncryptedDefault do |error|
        logger.warn("OpenBolt #{openbolt_surface} missing encrypted default failure: #{error.message}")
        render_json_error(error.message, :bad_request)
      end
    end

    def openbolt_surface
      self.class.name.start_with?('Api::') ? 'API' : 'UI'
    end

    # before_action helpers shared by UI and API controllers
    def load_smart_proxy
      smart_proxy_id = params[:smart_proxy_id]
      if smart_proxy_id.blank?
        render_json_error('Smart Proxy ID is required', :bad_request)
        return
      end
      @smart_proxy = SmartProxy.authorized(:view_smart_proxies).find_by(id: smart_proxy_id)
      return if @smart_proxy
      render_json_error("Smart Proxy with ID #{smart_proxy_id} not found or not authorized", :not_found)
    end

    def load_openbolt_api
      return unless @smart_proxy
      @openbolt_api = ProxyAPI::Openbolt.new(url: @smart_proxy.url)
    rescue StandardError => e
      Foreman::Logging.exception("load_openbolt_api for proxy #{@smart_proxy.name}", e)
      render_json_error('Failed to connect to Smart Proxy', :bad_gateway)
    end

    # Matches Foreman's custom_error template so UI and API errors share one shape.
    def render_json_error(message, status)
      render json: { error: { message: message } }, status: status
    end
  end
end
