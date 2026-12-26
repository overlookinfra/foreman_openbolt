# frozen_string_literal: true

require 'foreman/logging'
require 'proxy_api/openbolt'

module Api
  module V2
    class OpenboltBaseController < Api::V2::BaseController
      include Api::Version2

      # Apipie takes inherited parameters only from the direct parent class, so
      # the 2 that Foreman documents for every API action are repeated here.
      resource_description do
        api_version 'v2'
        param :location_id, Integer, required: false, desc: N_('Set the current location context for the request')
        param :organization_id, Integer, required: false, desc: N_('Set the current organization context for the request')
      end

      rescue_from ForemanOpenbolt::JobLauncher::LaunchError do |error|
        logger.warn("OpenBolt API launch failed: #{error.class}: #{error.message}")
        render_json_error(error.message, :bad_request)
      end

      rescue_from ForemanOpenbolt::JobLauncher::PartialLaunchError do |error|
        Foreman::Logging.exception("OpenBolt API partial launch failure: #{error.message}", error, level: :error)
        render_json_error(error.message, :internal_server_error)
      end

      rescue_from ProxyAPI::ProxyException do |error|
        Foreman::Logging.exception('OpenBolt API proxy call failed', error, level: :error)
        render_json_error("Smart Proxy error: #{error.message}", :bad_gateway)
      end

      rescue_from ForemanOpenbolt::OptionDefaults::MissingEncryptedDefault do |error|
        logger.warn("OpenBolt API missing encrypted default failure: #{error.message}")
        render_json_error(error.message, :bad_request)
      end

      private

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
        Foreman::Logging.exception("load_openbolt_api for proxy #{@smart_proxy.name}", e, level: :error)
        render_json_error('Failed to connect to Smart Proxy', :bad_gateway)
      end

      # Matches the shape of Foreman's custom_error template.
      def render_json_error(message, status)
        render json: { error: { message: message } }, status: status
      end
    end
  end
end
