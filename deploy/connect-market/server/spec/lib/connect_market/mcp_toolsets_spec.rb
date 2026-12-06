require 'rails_helper'

RSpec.describe ConnectMarket::McpToolsets do
  def fake_tool(toolset:, mutating: false)
    Class.new do
      define_singleton_method(:toolset) { toolset }
      define_singleton_method(:mutating?) { mutating }
    end.new
  end

  let(:search) { fake_tool(toolset: :catalog) }
  let(:add) { fake_tool(toolset: :cart, mutating: true) }
  let(:orders) { fake_tool(toolset: :orders) }
  let(:tools) { [search, add, orders] }

  describe '.filter' do
    it 'offers the requested toolsets' do
      expect(described_class.filter(tools, requested: %w[catalog], default: %i[cart], read_only: false)).to eq([search])
    end

    it 'offers the default toolsets when none are requested' do
      expect(described_class.filter(tools, requested: [], default: %i[cart orders], read_only: false)).to eq([add, orders])
    end

    it 'drops mutating tools when read only' do
      expect(described_class.filter(tools, requested: %w[catalog cart orders], default: [], read_only: true))
        .to eq([search, orders])
    end

    it 'offers nothing for a toolset that only has mutating tools, when read only' do
      expect(described_class.filter(tools, requested: %w[cart], default: [], read_only: true)).to eq([])
    end

    it 'ignores an unknown toolset name' do
      expect(described_class.filter(tools, requested: %w[catalog nope], default: [], read_only: false)).to eq([search])
    end
  end

  describe '.requested_from' do
    it 'reads the query parameter first' do
      request = double(query_parameters: { 'toolsets' => 'catalog, cart' }, headers: { 'X-Connect-Toolsets' => 'orders' })

      expect(described_class.requested_from(request)).to eq(%w[catalog cart])
    end

    it 'falls back to the header' do
      request = double(query_parameters: {}, headers: { 'X-Connect-Toolsets' => 'orders' })

      expect(described_class.requested_from(request)).to eq(%w[orders])
    end

    it 'is empty when neither is sent' do
      request = double(query_parameters: {}, headers: {})

      expect(described_class.requested_from(request)).to eq([])
    end
  end

  describe '.read_only?' do
    it 'is true for the query parameter' do
      expect(described_class.read_only?(double(query_parameters: { 'read_only' => '1' }, headers: {}))).to be(true)
    end

    it 'is true for the header' do
      expect(described_class.read_only?(double(query_parameters: {}, headers: { 'X-Connect-Read-Only' => '1' }))).to be(true)
    end

    it 'is false otherwise' do
      expect(described_class.read_only?(double(query_parameters: { 'read_only' => '0' }, headers: {}))).to be(false)
    end
  end
end
