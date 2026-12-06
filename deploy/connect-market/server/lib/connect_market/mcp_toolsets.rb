module ConnectMarket
  # Which tools an MCP server offers for one request. A client names toolsets
  # in the URL (`?toolsets=catalog,cart`) or in `X-Connect-Toolsets`, and asks
  # for read-only tools with `?read_only=1` or `X-Connect-Read-Only: 1`.
  module McpToolsets
    # tools: Array of Spree::AgentTool instances; each tool class responds to `toolset` (Symbol) and `mutating?`.
    def self.filter(tools, requested:, default:, read_only:)
      wanted = (requested.presence || default).map(&:to_sym)
      tools.select { |t| wanted.include?(t.class.toolset) && (!read_only || !t.class.mutating?) }
    end

    def self.requested_from(request)
      raw = request.query_parameters['toolsets'].presence || request.headers['X-Connect-Toolsets']
      raw.to_s.split(',').map(&:strip).reject(&:blank?).first(10)
    end

    def self.read_only?(request)
      request.query_parameters['read_only'] == '1' || request.headers['X-Connect-Read-Only'] == '1'
    end
  end
end
