# frozen_string_literal: true

# Tests for ru.rb. Each test builds a small tree in a temporary folder and runs the tool on it.
# Run: ruby deploy/connect-market/i18n/test_ru.rb

require 'minitest/autorun'
require 'fileutils'
require 'json'
require 'open3'
require 'psych'
require 'rbconfig'
require 'tmpdir'

class RuToolTest < Minitest::Test
  TOOL = File.join(__dir__, 'ru.rb')
  CORE = 'packages/dashboard-core/src/locales'
  PLACEHOLDER = /\{\{[^{}]*\}\}|%\{[^{}]*\}/

  def setup
    @root = Dir.mktmpdir('ru-i18n-test')
    @dir = File.join(@root, 'work')
  end

  def teardown
    FileUtils.remove_entry(@root)
  end

  def write(relative, content)
    path = File.join(@root, relative)
    FileUtils.mkdir_p(File.dirname(path))
    File.write(path, content.is_a?(String) ? content : JSON.pretty_generate(content))
  end

  def read(relative)
    File.read(File.join(@root, relative))
  end

  def run_tool(*args)
    out, err, status = Open3.capture3({ 'I18N_ROOT' => @root }, RbConfig.ruby, TOOL, *args)
    [out + err, status.exitstatus]
  end

  def src_entries
    Dir.glob(File.join(@dir, '*.src.json')).sort.each_with_object({}) do |file, all|
      all.merge!(JSON.parse(File.read(file)))
    end
  end

  # A fake translator: keeps every placeholder and adds Cyrillic text.
  def translate(entry)
    tokens = entry['en'].scan(PLACEHOLDER).join(' ')
    ['Перевод', tokens].reject(&:empty?).join(' ')
  end

  def write_translations(src_dir, values_for)
    Dir.glob(File.join(src_dir, '*.src.json')).each do |src|
      payload = JSON.parse(File.read(src)).to_h { |id, entry| [id, values_for.call(id, entry)] }
      File.write(src.sub('.src.json', '.ru.json'), JSON.pretty_generate(payload))
    end
  end

  def panel_en
    {
      'app' => { 'title' => 'Admin', 'hello' => 'Hello world' },
      'cart' => { 'item_one' => '{{count}} item', 'item_other' => '{{count}} items' },
      'stock_other' => '{{count}} in stock',
      'reason_other' => 'Other reason',
      'x' => { 'a.b' => 'Dotted key' }
    }
  end

  def setup_panel
    write("#{CORE}/en.json", panel_en)
    write("#{CORE}/pl.json", { 'stock_few' => '{{count}} на складе' })
    write("#{CORE}/ru.json", { 'app' => { 'title' => 'Админка' } })
  end

  def test_export_finds_missing_keys_skips_present_and_expands_plurals
    setup_panel
    out, status = run_tool('export', @dir)

    assert_equal 0, status, out
    ids = src_entries.keys
    assert_includes ids, 'core|app.hello'
    assert_includes ids, 'core|x.a~1b'
    refute_includes ids, 'core|app.title'
    %w[one few many other].each { |form| assert_includes ids, "core|cart.item|#{form}" }
    %w[one few many other].each { |form| assert_includes ids, "core|stock|#{form}" }
    assert_equal 'few', src_entries['core|cart.item|few']['form']
    assert_equal '{{count}} items', src_entries['core|cart.item|few']['en']
    assert_equal '{{count}} item', src_entries['core|cart.item|one']['en']
    assert_match(/^  core: \d+ entries, \d+ characters$/, out)
  end

  def test_key_ending_in_other_without_count_or_group_stays_a_normal_key
    setup_panel
    run_tool('export', @dir)

    assert_includes src_entries.keys, 'core|reason_other'
    refute_includes src_entries.keys, 'core|reason|other'
    assert_nil src_entries['core|reason_other']['form']
  end

  def test_export_import_then_check_is_clean_and_second_export_is_empty
    setup_panel
    run_tool('export', @dir)
    write_translations(@dir, ->(_id, entry) { translate(entry) })

    out, status = run_tool('import', @dir)
    assert_equal 0, status, out

    out, status = run_tool('check')
    assert_equal 0, status, out

    run_tool('export', @dir)
    assert_empty Dir.glob(File.join(@dir, '*.src.json'))
    out, status = run_tool('export', @dir)
    assert_equal 0, status
    assert_includes out, '0 files'
  end

  def test_import_refuses_a_lost_count_and_writes_nothing
    setup_panel
    run_tool('export', @dir)
    before = read("#{CORE}/ru.json")
    write_translations(@dir, lambda do |id, entry|
      id == 'core|cart.item|one' ? 'Один товар' : translate(entry)
    end)

    out, status = run_tool('import', @dir)

    assert_equal 1, status
    assert_includes out, 'nothing written'
    assert_includes out, '{{count}}'
    assert_equal before, read("#{CORE}/ru.json")
    refute File.exist?(File.join(@root, 'deploy/connect-market/server/config/locales/spree.ru.yml'))
  end

  def test_yaml_keys_on_and_no_stay_strings_and_connect_market_wins
    write('spree/core/config/locales/en.yml', <<~YAML)
      en:
        spree:
          on: 'On'
          no: 'No'
          greeting: Hello there
          count_items:
            one: "1 item"
            other: "%{count} items"
    YAML
    write('deploy/connect-market/server/config/locales/connect_market.ru.yml', <<~YAML)
      ru:
        spree:
          greeting: Здравствуйте
    YAML

    run_tool('export', @dir)
    ids = src_entries.keys
    assert_includes ids, 'rails|spree.on'
    assert_includes ids, 'rails|spree.no'
    assert_includes ids, 'rails|spree.count_items|few'
    refute(ids.any? { |id| id.include?('greeting') }, 'connect_market.ru.yml must win over the export')

    write_translations(@dir, ->(_id, entry) { translate(entry) })
    out, status = run_tool('import', @dir)
    assert_equal 0, status, out

    text = read('deploy/connect-market/server/config/locales/spree.ru.yml')
    assert_includes text, "'on':"
    assert_includes text, "'no':"
    loaded = Psych.safe_load(text)['ru']['spree']
    assert_equal %w[count_items no on], loaded.keys.sort
    assert_equal 'Перевод', loaded['on']
    assert_equal %w[few many one other], loaded['count_items'].keys.sort
    refute_includes text, 'greeting'

    out, status = run_tool('check')
    assert_equal 0, status, out
  end

  def test_check_reports_each_kind_of_problem
    write("#{CORE}/en.json", {
      'brand' => 'Hello',
      'count' => 'Click {{count}} times',
      'empty' => 'Save',
      'same' => 'Settings',
      'product' => 'Connect Market',
      'open' => 'Open source project',
      'missing' => 'Never translated'
    })
    write("#{CORE}/ru.json", {
      'brand' => 'Spree магазин',
      'count' => 'Нажмите несколько раз',
      'empty' => '',
      'same' => 'Settings',
      'product' => 'Connect Market',
      'open' => 'Open source проект'
    })

    out, status = run_tool('check')

    assert_equal 1, status
    assert_includes out, 'no Russian text'
    assert_includes out, 'the value is empty'
    assert_includes out, 'placeholders differ'
    assert_includes out, 'names Spree or an open-source phrase'
    assert_includes out, 'it is still the English text'
    refute_includes out, 'core|product:'
    assert_includes out, 'core|brand'
    assert_includes out, 'core|missing'
  end

  def test_lint_checks_one_pair_of_files
    write("work/001.src.json", JSON.generate('core|a' => { 'en' => 'Hello' }))
    write("work/001.ru.json", JSON.generate('core|a' => 'Hello'))

    out, status = run_tool('lint', "#{@dir}/001.src.json", "#{@dir}/001.ru.json")

    assert_equal 1, status
    assert_includes out, 'it is still the English text'
  end
end
