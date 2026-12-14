#!/usr/bin/env ruby
# frozen_string_literal: true

# Russian texts for Connect Market: export what lacks Russian, merge translations, check them.
#
#   ruby deploy/connect-market/i18n/ru.rb export <dir> [--size 11000]
#   ruby deploy/connect-market/i18n/ru.rb import <dir>
#   ruby deploy/connect-market/i18n/ru.rb lint <NNN.src.json> <NNN.ru.json>
#   ruby deploy/connect-market/i18n/ru.rb check
#
# Set I18N_ROOT to run on another tree with the same layout (the tests do).
# An id is "<source>|<path>", plus "|<form>" for a plural form. In a path, "~" is written "~0",
# "." as "~1" and "|" as "~2", so a key that contains a dot stays one key.

require 'json'
require 'psych'
require 'set'
require 'fileutils'

module ConnectMarketRu
  USAGE = 'usage: ru.rb export <dir> [--size N] | import <dir> | lint <src.json> <ru.json> | check'

  PANELS = [
    ['core', 'packages/dashboard-core/src/locales'],
    ['dashboard', 'packages/dashboard/src/locales'],
    ['seller', 'packages/seller-dashboard/src/locales'],
    ['brand', 'deploy/connect-market/dashboard-brand/locales']
  ].freeze
  GEM_EN_FILES = %w[spree/core spree/api spree/emails].map { |gem| "#{gem}/config/locales/en.yml" }.freeze
  PROVIDER_EN_GLOB = 'spree/providers/*/config/locales/en.yml'
  CONNECT_RU = 'deploy/connect-market/server/config/locales/connect_market.ru.yml'
  SPREE_RU = 'deploy/connect-market/server/config/locales/spree.ru.yml'
  YAML_HEADER = "# Written by deploy/connect-market/i18n/ru.rb. Do not edit by hand.\n"

  # Ids whose Russian may equal the English text. The orchestrator fills it after translation.
  SAME_AS_ENGLISH = %w[
    core|admin.products.seo.slug_placeholder
    dashboard|admin.categories.seo.preview_slug_placeholder
    dashboard|admin.collections.seo.preview_slug_placeholder
    dashboard|admin.enterprise.badge
    dashboard|admin.enterprise.previews.shopify.nav
    dashboard|admin.fields.commission_rate.code.placeholder
    dashboard|admin.fields.custom_field_definition.namespace.placeholder
    dashboard|admin.fields.oauth_application.name.placeholder
    dashboard|admin.fields.policy.slug.placeholder
    dashboard|admin.fields.seller.name.placeholder
    dashboard|admin.fields.store.facebook.label
    dashboard|admin.fields.store.instagram.label
    dashboard|admin.fields.store.twitter.label
    dashboard|admin.mcp_connect.surfaces.chatgpt.cli
    dashboard|admin.mcp_connect.surfaces.claude.cli
    dashboard|admin.pages.settings.emails.branding.fonts.georgia
    dashboard|admin.pages.settings.emails.branding.fonts.helvetica
    dashboard|admin.pages.settings.emails.branding.fonts.lato
    dashboard|admin.pages.settings.emails.branding.fonts.merriweather
    dashboard|admin.pages.settings.emails.branding.fonts.roboto
    dashboard|admin.products.seo.slug_placeholder
    brand|connect_market.api_keys.connect.mcp
    rails|spree.iso
  ].freeze
  PRODUCT_NAMES = ['Connect Market', 'Connect ID', 'Stripe', 'Adyen', 'PayPal', 'Avalara', 'EasyPost',
                   'Meilisearch', 'Klaviyo', 'API', 'SDK', 'MCP', 'SKU'].freeze

  PLURAL_KEYS = %w[zero one two few many other].freeze
  FORM_ORDER = %w[zero one few many other].freeze
  RU_FORMS = %w[one few many other].freeze
  FORM_SUFFIX = /\A(.+)_(zero|one|few|many|other)\z/
  PLACEHOLDER = /\{\{[^{}]*\}\}|%\{[^{}]*\}|\$t\([^)]*\)|<\/?[A-Za-z0-9][^<>]*>/
  COUNT_PLACEHOLDERS = ['{{count}}', '%{count}'].freeze
  BRAND_EXEMPT = [/X-Spree-[\w-]*/, /Spree::[\w:]*/, %r{@spree/[\w./-]*}].freeze
  BRAND_WORDS = [/\bspree\b/i, /spreecommerce/i, /open source/i, /открытый исходный код/i].freeze
  URL = %r{https?://\S+}
  EMAIL = /\S+@\S+/

  # One English text that needs a Russian text. Plural forms have a form.
  class Unit
    attr_reader :source, :logical, :form, :en, :file, :write

    def initialize(source:, logical:, form:, en:, file:, write:)
      @source = source
      @logical = logical
      @form = form
      @en = en
      @file = file
      @write = write
    end

    def id_base
      "#{source}|#{logical.map { |segment| ConnectMarketRu.escape(segment) }.join('.')}"
    end

    def id
      form ? "#{id_base}|#{form}" : id_base
    end

    def group
      [source, logical] if form
    end

    # The same English text under the same key in two panels is translated once.
    def dedupe_key
      source == 'rails' ? [id] : [logical, form, en]
    end
  end

  # Everything the tool knows about the English and Russian files of one tree.
  class Catalog
    attr_reader :units, :by_id, :rails_paths, :connect_paths, :rails_ru, :spree_ru, :json

    def initialize(root)
      @root = root
      @units = []
      @by_id = {}
      @json = {}
      PANELS.each { |source, dir| load_panel(source, dir) }
      load_rails
    end

    def ru_value(unit)
      if unit.source == 'rails'
        value = @rails_ru[unit.logical]
        unit.form ? (value.is_a?(Hash) ? value[unit.form] : nil) : value
      else
        ConnectMarketRu.dig(@json[unit.source][:ru], unit.write)
      end
    end

    def unit_problems
      @unit_problems ||= @units.to_h { |unit| [unit, ConnectMarketRu.value_problems(unit.id_base, unit.form, unit.en, ru_value(unit))] }
    end

    # Every unit with a problem, and every form of a plural group that has one.
    def needed_units
      problems = unit_problems
      bad_groups = Set.new(@units.select { |unit| unit.form && !problems[unit].empty? }.map(&:group))
      @units.select { |unit| !problems[unit].empty? || (unit.form && bad_groups.include?(unit.group)) }
    end

    def orphan_rails_leaves
      @rails_ru.reject { |path, _| @rails_paths.include?(path) }
    end

    private

    def relative(path)
      path.delete_prefix("#{@root}/")
    end

    def add(source, logical, form, en, file, write)
      return if en.strip.empty?

      unit = Unit.new(source: source, logical: logical, form: form, en: en, file: file, write: write)
      abort "duplicate English key: #{unit.id}" if @by_id.key?(unit.id)
      @units << unit
      @by_id[unit.id] = unit
    end

    def load_panel(source, dir)
      en_path = File.join(@root, dir, 'en.json')
      return unless File.exist?(en_path)

      pl_path = File.join(@root, dir, 'pl.json')
      ru_path = File.join(@root, dir, 'ru.json')
      en = ConnectMarketRu.read_json(en_path)
      pl = File.exist?(pl_path) ? ConnectMarketRu.read_json(pl_path) : {}
      ru = File.exist?(ru_path) ? ConnectMarketRu.read_json(ru_path) : {}
      @json[source] = { en: en, pl: pl, ru: ru, ru_path: ru_path, ru_display: relative(ru_path) }
      walk_json(source, en, pl, [], relative(ru_path))
    end

    def walk_json(source, obj, pl, prefix, file)
      groups = ConnectMarketRu.plural_groups(obj, pl)
      done = Set.new
      obj.each do |key, value|
        match = key.match(ConnectMarketRu::FORM_SUFFIX)
        if match && groups.key?(match[1])
          next unless done.add?(match[1])

          groups[match[1]].each do |form, text|
            add(source, prefix + [match[1]], form, text, file, prefix + ["#{match[1]}_#{form}"])
          end
        elsif value.is_a?(Hash)
          walk_json(source, value, ConnectMarketRu.child_plural(pl, key), prefix + [key], file)
        elsif value.is_a?(String)
          add(source, prefix + [key], nil, value, file, prefix + [key])
        elsif value.is_a?(Array)
          abort "#{file}: arrays are not supported in panel files (#{(prefix + [key]).join('.')})"
        end
      end
    end

    def load_rails
      en_files = GEM_EN_FILES.map { |file| File.join(@root, file) } +
                 Dir.glob(File.join(@root, PROVIDER_EN_GLOB)).sort
      en_files = en_files.select { |file| File.exist?(file) }

      gem_ru = {}
      en_files.each do |en_file|
        ru_file = en_file.sub(/en\.yml\z/, 'ru.yml')
        next unless File.exist?(ru_file)

        ConnectMarketRu.flatten_ru(ConnectMarketRu.load_yaml(ru_file, 'ru'), [], gem_ru)
      end
      spree_ru = ConnectMarketRu.flatten_ru(ConnectMarketRu.load_yaml(File.join(@root, SPREE_RU), 'ru'), [], {})
      connect_ru = ConnectMarketRu.flatten_ru(ConnectMarketRu.load_yaml(File.join(@root, CONNECT_RU), 'ru'), [], {})
      @spree_ru = spree_ru
      @connect_paths = Set.new(connect_ru.keys)
      @rails_ru = gem_ru.merge(spree_ru).merge(connect_ru)

      en_files.each do |en_file|
        tree = ConnectMarketRu.load_yaml(en_file, 'en')
        walk_yaml(tree, [], relative(en_file))
      end
      @rails_paths = Set.new(@units.select { |unit| unit.source == 'rails' }.map(&:logical))
    end

    def walk_yaml(node, prefix, file)
      case node
      when Hash
        if ConnectMarketRu.plural_hash?(node)
          forms = RU_FORMS.to_h { |form| [form, node[form].is_a?(String) ? node[form] : node['other']] }
          forms['zero'] = node['zero'] if node['zero'].is_a?(String)
          forms.each { |form, text| add('rails', prefix, form, text, file, nil) }
        else
          node.each { |key, value| walk_yaml(value, prefix + [key], file) }
        end
      when Array
        node.each_with_index { |value, index| walk_yaml(value, prefix + [index], file) }
      when String
        add('rails', prefix, nil, node, file, nil)
      end
    end
  end

  def self.escape(segment)
    segment.to_s.gsub('~', '~0').gsub('.', '~1').gsub('|', '~2')
  end

  def self.root
    ENV.fetch('I18N_ROOT') { File.expand_path('../../..', __dir__) }
  end

  def self.read_json(path)
    JSON.parse(File.read(path))
  rescue JSON::ParserError => e
    abort "#{path}: invalid JSON (#{e.message})"
  end

  def self.dig(obj, path)
    path.reduce(obj) { |node, key| node.is_a?(Hash) ? node[key] : nil }
  end

  def self.child_plural(pl, key)
    pl.is_a?(Hash) && pl[key].is_a?(Hash) ? pl[key] : {}
  end

  # Plural groups of one JSON object: base => { form => English text }.
  def self.plural_groups(obj, pl)
    groups = {}
    obj.each do |key, value|
      next unless value.is_a?(String) && key.end_with?('_other')

      base = key.delete_suffix('_other')
      next if base.empty?

      one = obj["#{base}_one"]
      counted = value.include?('{{count}}') && pl.is_a?(Hash) && pl.key?("#{base}_few")
      next unless one.is_a?(String) || counted

      forms = RU_FORMS.to_h do |form|
        text = obj["#{base}_#{form}"]
        [form, text.is_a?(String) ? text : value]
      end
      forms['one'] = one.is_a?(String) ? one : value
      zero = obj["#{base}_zero"]
      forms['zero'] = zero if zero.is_a?(String)
      groups[base] = forms
    end
    groups
  end

  def self.load_yaml(path, locale)
    return {} unless File.exist?(path)

    tree = yaml_value(Psych.parse_file(path).root)
    tree.is_a?(Hash) && tree[locale].is_a?(Hash) ? tree[locale] : {}
  end

  # Keys stay the strings in the file ("on" and "no" are not booleans here).
  def self.yaml_value(node)
    case node
    when Psych::Nodes::Mapping
      node.children.each_slice(2).with_object({}) do |(key, value), hash|
        hash[key.value] = yaml_value(value) if key.is_a?(Psych::Nodes::Scalar)
      end
    when Psych::Nodes::Sequence then node.children.map { |child| yaml_value(child) }
    when Psych::Nodes::Scalar then node.to_ruby
    end
  end

  def self.plural_hash?(node)
    node.is_a?(Hash) && node.key?('one') && node.key?('other') &&
      node.keys.all? { |key| PLURAL_KEYS.include?(key) } && node.values.all?(String)
  end

  # Leaves of a Russian YAML tree: path (array) => value. A plural hash is one leaf.
  def self.flatten_ru(node, prefix, out)
    case node
    when Hash
      if !prefix.empty? && plural_hash?(node)
        out[prefix] = node
      else
        node.each { |key, value| flatten_ru(value, prefix + [key], out) }
      end
    when Array
      node.each_with_index { |value, index| flatten_ru(value, prefix + [index], out) }
    when nil
      nil
    else
      out[prefix] = node
    end
    out
  end

  def self.value_problems(id_base, form, en, value)
    return [[:missing, 'no Russian text']] if value.nil?
    return [[:not_text, 'the value is not text']] unless value.is_a?(String)
    return [[:empty, 'the value is empty']] if value.strip.empty?

    problems = []
    if en
      english, russian = placeholder_lists(form, en, value)
      unless english == russian
        problems << [:placeholders, "placeholders differ (English #{english.inspect}, Russian #{russian.inspect})"]
      end
    end
    problems << [:brand, 'it names Spree or an open-source phrase; write Connect Market'] if brand?(value)
    problems << [:same_as_english, 'it is still the English text'] if en && same_as_english?(id_base, en, value)
    problems
  end

  def self.entry_problems(id, form, en, value)
    id_base = form ? id.delete_suffix("|#{form}") : id
    value_problems(id_base, form, en, value)
  end

  # The form "one" may carry a count in Russian (21 товар) even when English "one" has none.
  def self.placeholder_lists(form, en, value)
    english = en.scan(PLACEHOLDER).sort
    russian = value.scan(PLACEHOLDER)
    russian = russian.reject { |token| COUNT_PLACEHOLDERS.include?(token) } if form == 'one' && COUNT_PLACEHOLDERS.none? { |token| en.include?(token) }
    [english, russian.sort]
  end

  def self.brand?(text)
    stripped = BRAND_EXEMPT.reduce(text) { |current, pattern| current.gsub(pattern, ' ') }
    BRAND_WORDS.any? { |pattern| stripped.match?(pattern) }
  end

  def self.same_as_english?(id_base, en, value)
    return false unless value == en && value.match?(/[A-Za-z]/) && !value.match?(/\p{Cyrillic}/) && value.length > 3
    return false if SAME_AS_ENGLISH.include?(id_base)

    rest = value.gsub(PLACEHOLDER, ' ').gsub(URL, ' ').gsub(EMAIL, ' ').gsub(/`[^`]*`/, ' ')
    PRODUCT_NAMES.each { |name| rest = rest.gsub(name, ' ') }
    return false unless rest.match?(/[a-z]/)
    return false if rest.split.size == 1 && rest.strip.match?(%r{[_./:()#@]|[a-z][A-Z]})

    true
  end

  def self.set_path(tree, path, value)
    node = tree
    path[0..-2].each_with_index do |segment, index|
      node[segment] ||= path[index + 1].is_a?(Integer) ? [] : {}
      node = node[segment]
    end
    node[path.last] = value
  end

  # Panel JSON in the order of the English file; plural forms in the order zero, one, few, many, other.
  def self.render_json(obj, pl, prefix, values)
    groups = plural_groups(obj, pl)
    out = {}
    done = Set.new
    obj.each do |key, value|
      match = key.match(FORM_SUFFIX)
      if match && groups.key?(match[1])
        next unless done.add?(match[1])

        FORM_ORDER.each do |form|
          text = values[prefix + ["#{match[1]}_#{form}"]]
          out["#{match[1]}_#{form}"] = text if text
        end
      elsif value.is_a?(Hash)
        child = render_json(value, child_plural(pl, key), prefix + [key], values)
        out[key] = child unless child.empty?
      elsif value.is_a?(String)
        text = values[prefix + [key]]
        out[key] = text if text
      end
    end
    out
  end

  def self.export(dir, size)
    catalog = Catalog.new(root)
    seen = Set.new
    entries = catalog.needed_units.select { |unit| seen.add?(unit.dedupe_key) }

    chunks = []
    items = []
    entries.each do |unit|
      if unit.form && items.last && items.last.first.group == unit.group
        items.last << unit
      else
        items << [unit]
      end
    end
    current = []
    chars = 0
    current_rails = nil
    items.each do |item|
      rails = item.first.source == 'rails'
      item_chars = item.sum { |unit| unit.en.length }
      if !current.empty? && (chars + item_chars > size || rails != current_rails)
        chunks << current
        current = []
        chars = 0
      end
      current_rails = rails
      current.concat(item)
      chars += item_chars
    end
    chunks << current unless current.empty?

    FileUtils.mkdir_p(dir)
    Dir.glob(File.join(dir, '*.src.json')).each do |file|
      File.delete(file) if File.basename(file).match?(/\A\d{3}\.src\.json\z/)
    end
    chunks.each_with_index do |chunk, index|
      payload = chunk.to_h do |unit|
        entry = { 'en' => unit.en }
        entry['form'] = unit.form if unit.form
        [unit.id, entry]
      end
      File.write(File.join(dir, format('%03d.src.json', index + 1)), JSON.pretty_generate(payload) + "\n")
    end

    totals = Hash.new { |hash, key| hash[key] = [0, 0] }
    entries.each do |unit|
      totals[unit.source][0] += 1
      totals[unit.source][1] += unit.en.length
    end
    puts "export: #{chunks.size} files in #{dir}"
    totals.each { |source, (count, count_chars)| puts "  #{source}: #{count} entries, #{count_chars} characters" }
    puts "  total: #{entries.size} entries"
  end

  def self.import(dir)
    catalog = Catalog.new(root)
    src_files = Dir.glob(File.join(dir, '*.src.json')).select { |file| File.basename(file).match?(/\A\d{3}\.src\.json\z/) }.sort
    abort "no NNN.src.json files in #{dir}" if src_files.empty?

    problems = []
    translations = {}
    src_files.each do |src_path|
      name = File.basename(src_path, '.src.json')
      src = read_json(src_path)
      ru_path = File.join(dir, "#{name}.ru.json")
      ru = File.exist?(ru_path) ? read_json(ru_path) : {}
      ru.each_key { |id| problems << "#{name}.ru.json: unknown id #{id}" unless src.key?(id) }
      src.each do |id, info|
        unit = catalog.by_id[id]
        if unit.nil?
          problems << "#{id}: not in the English files any more; export again"
        elsif unit.en != info['en']
          problems << "#{id}: the English text changed since the export; export again"
        elsif !ru.key?(id)
          problems << "#{id}: no translation in #{name}.ru.json"
        else
          found = entry_problems(id, info['form'], info['en'], ru[id])
          found.each { |_, message| problems << "#{id}: #{message}" }
          translations[id] = ru[id] if found.empty?
        end
      end
    end
    Dir.glob(File.join(dir, '*.ru.json')).each do |file|
      name = File.basename(file, '.ru.json')
      next unless name.match?(/\A\d{3}\z/)

      problems << "#{name}.ru.json has no #{name}.src.json" unless File.exist?(File.join(dir, "#{name}.src.json"))
    end

    by_key = {}
    translations.each_key { |id| by_key[catalog.by_id[id].dedupe_key] = translations[id] }
    assigned = {}
    catalog.needed_units.each do |unit|
      value = by_key[unit.dedupe_key]
      if value
        assigned[unit] = value
      else
        problems << "#{unit.id}: not in the export; export again"
      end
    end

    unless problems.empty?
      problems.each { |line| puts line }
      puts "import: nothing written (#{problems.size} problems)"
      exit 1
    end

    catalog.json.each do |source, state|
      values = {}
      catalog.units.each do |unit|
        values[unit.write] = assigned.fetch(unit) { catalog.ru_value(unit) } if unit.source == source
      end
      rendered = render_json(state[:en], state[:pl], [], values)
      next if rendered.empty? && !File.exist?(state[:ru_path])

      File.write(state[:ru_path], JSON.pretty_generate(rendered) + "\n")
    end

    tree = {}
    catalog.spree_ru.each do |path, value|
      next unless catalog.rails_paths.include?(path) && !catalog.connect_paths.include?(path)

      set_path(tree, path, value)
    end
    groups = {}
    assigned.each do |unit, value|
      next unless unit.source == 'rails'

      if unit.form
        (groups[unit.logical] ||= {})[unit.form] = value
      else
        set_path(tree, unit.logical, value)
      end
    end
    groups.each { |path, forms| set_path(tree, path, forms) }
    FileUtils.mkdir_p(File.dirname(File.join(root, SPREE_RU)))
    File.write(File.join(root, SPREE_RU),
               YAML_HEADER + Psych.dump({ 'ru' => tree }, line_width: -1).delete_prefix("---\n"))
    puts "import: #{assigned.size} Russian texts merged into #{catalog.json.size} panel files and #{SPREE_RU}"
  end

  def self.lint(src_path, ru_path)
    src = read_json(src_path)
    ru = read_json(ru_path)
    problems = []
    ru.each_key { |id| problems << "#{id}: not in #{File.basename(src_path)}" unless src.key?(id) }
    src.each do |id, info|
      if ru.key?(id)
        entry_problems(id, info['form'], info['en'], ru[id]).each { |_, message| problems << "#{id}: #{message}" }
      else
        problems << "#{id}: no translation"
      end
    end
    report(problems, "lint: #{src.size} entries, no problems")
  end

  def self.check
    catalog = Catalog.new(root)
    problems = []
    catalog.units.each do |unit|
      location = unit.source == 'rails' ? unit.file : catalog.json[unit.source][:ru_display]
      catalog.unit_problems[unit].each { |_, message| problems << "#{location}: #{unit.id}: #{message}" }
    end
    catalog.orphan_rails_leaves.each do |path, value|
      values = value.is_a?(Hash) ? value.values : [value]
      values.grep(String).each do |text|
        value_problems(nil, nil, nil, text).each do |_, message|
          problems << "Russian only (no English key): #{path.join('.')}: #{message}"
        end
      end
    end
    report(problems, "check: #{catalog.units.size} English texts, all Russian is complete and clean")
  end

  def self.report(problems, ok_message)
    if problems.empty?
      puts ok_message
    else
      problems.each { |line| puts line }
      puts "#{problems.size} problems"
      exit 1
    end
  end

  def self.read_size(args)
    index = args.index('--size')
    return 11_000 unless index

    size = Integer(args[index + 1].to_s, exception: false)
    abort USAGE unless size&.positive?

    size
  end

  def self.main(argv)
    command, *args = argv
    case command
    when 'export'
      dir = args.first
      abort USAGE unless dir

      export(File.expand_path(dir), read_size(args))
    when 'import'
      abort USAGE unless args.first

      import(File.expand_path(args.first))
    when 'lint'
      abort USAGE unless args.size == 2

      lint(File.expand_path(args[0]), File.expand_path(args[1]))
    when 'check'
      check
    else
      abort USAGE
    end
  end
end

ConnectMarketRu.main(ARGV) if __FILE__ == $PROGRAM_NAME
