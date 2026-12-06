require 'rails_helper'

RSpec.describe 'Connect Market staff MCP tool brand' do
  let!(:store) { create(:store, default: true) }
  let(:context) { Spree::AgentTools::Context.new(store: store, user: create(:admin_user)) }
  let(:original_tools) { Spree.admin_agent_tools.available_for(context) }
  let(:built_tools) { original_tools.map { |tool| Spree::Mcp::ToolAdapter.build(tool) } }

  it 'offers tools to the staff server' do
    expect(Spree::Mcp::Server.for(context).name).to eq('connect-market-admin')
    expect(built_tools).not_to be_empty
  end

  it 'keeps every tool name' do
    names = built_tools.map { |tool| tool.to_h[:name] }
    expect(names).to match_array(original_tools.map(&:tool_name))
    expect(names).to include('describe_resource')
  end

  it 'names no tool title or description Spree' do
    texts = built_tools.flat_map { |tool| [tool.title, tool.description] }.compact

    expect(texts).not_to be_empty
    texts.each do |text|
      expect(text).not_to match(ConnectMarket::Branding::BRAND_WORD)
    end
  end
end
