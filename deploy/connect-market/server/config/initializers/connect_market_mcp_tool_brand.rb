# Connect Market wording for the staff MCP tools. Titles and descriptions
# name Spree; tool names and parameters stay as they are, because clients and
# models key on them.
module ConnectMarket
  module McpToolBrand
    # The adapter caches schemas by tool class, so `class` must stay the
    # tool's own class rather than this wrapper.
    class BrandedTool < SimpleDelegator
      def class
        __getobj__.class
      end

      def title
        ConnectMarket::Branding.rebrand(__getobj__.title)
      end

      def description
        ConnectMarket::Branding.rebrand(__getobj__.description)
      end
    end

    def build(tool)
      super(BrandedTool.new(tool))
    end
  end
end

Rails.application.config.to_prepare do
  if defined?(Spree::Mcp::ToolAdapter)
    singleton = Spree::Mcp::ToolAdapter.singleton_class
    singleton.prepend(ConnectMarket::McpToolBrand) unless singleton.ancestors.include?(ConnectMarket::McpToolBrand)
  end
end
