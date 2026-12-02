# frozen_string_literal: true

module RuboCop
  module Cop
    module ADR
      # Fails on a constant or a call that an architecture decision bans, naming the decision.
      #
      # Copy this file to .rubocop/banned_api.rb and configure it in .rubocop.yml, one line per ban, the ADR in its reason:
      #
      #   require:
      #     - ./.rubocop/banned_api.rb
      #   ADR/BannedApi:
      #     Enabled: true
      #     Exclude: []                       # a ban has no file exclusions; exempt one line instead (see below)
      #     Banned:
      #       Time.now: "ADR-0007 time comes from the Clock"
      #       Net::HTTP: "ADR-0008 outbound HTTP goes through the client wrapper"
      #       Kernel.sleep: "ADR-0009 waiting goes through the scheduler"
      #       "#const_get": "ADR-0004 constants are named, so the architecture test can see them"
      #
      # "Const.method" bans that call ("Kernel.method" also bans the call without a receiver); "#method" bans the method
      # on any receiver; "Const" bans the constant and everything under it. The one place that must use it carries
      # "# rubocop:disable ADR/BannedApi -- <why>" on that line; Lint/RedundantCopDisableDirective fails it once it is
      # no longer needed.
      class BannedApi < Base
        MSG = "%<api>s is banned: %<why>s"

        def on_send(node)
          receiver = node.receiver
          name = if receiver.nil? then "Kernel"
                 elsif receiver.const_type? then receiver.const_name.delete_prefix("::")
                 end
          api = ["#{name}.#{node.method_name}", "##{node.method_name}"].find { |key| banned.key?(key) && !key.start_with?(".") }
          add_offense(node.loc.selector || node, message: format(MSG, api: api, why: banned[api])) if api
        end
        alias on_csend on_send

        def on_const(node)
          return if node.parent&.const_type? && node.parent.namespace.equal?(node)

          name = node.const_name.delete_prefix("::")
          api = banned.keys.find { |key| key.match?(/\A[A-Z]/) && !key.include?(".") && (name == key || name.start_with?("#{key}::")) }
          add_offense(node, message: format(MSG, api: api, why: banned[api])) if api
        end

        private

        def banned = cop_config.fetch("Banned", {})
      end
    end
  end
end
