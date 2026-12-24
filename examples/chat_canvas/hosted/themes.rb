require 'json'

# One palette for the desk, session panels and working canvas. Pages use these
# names and never literal colors. The terminal has separate themes.
module Themes
  LIGHT = {
    'page'=>'#ffffff', 'text'=>'#1c3333', 'muted'=>'#506b67', 'chrome'=>'#f6f8f6', 'sunken'=>'#eff3ef',
    'line'=>'#d7e0dc', 'field-line'=>'#c4d1ca', 'hover'=>'#dfede8', 'tint'=>'#e3f1ec',
    'active'=>'#d4e8df', 'active-text'=>'#104d41', 'active-line'=>'#c1dcd1',
    'accent'=>'#136453', 'primary'=>'#136453', 'primary-hover'=>'#0e4c40', 'on-primary'=>'#ffffff', 'focus'=>'#248575',
    'warn-bg'=>'#fff1da', 'warn-text'=>'#82430d', 'warn-line'=>'#efdab4', 'warn-hover'=>'#ffe8ba', 'flash'=>'#ffedbf',
    'danger-bg'=>'#f9e7dd', 'danger-text'=>'#8f3e1f', 'danger'=>'#984522',
    'masthead'=>'#14283b', 'masthead-text'=>'#ffffff', 'masthead-hover'=>'#265853', 'masthead-line'=>'#68948c',
    'dot'=>'#9aa9a8', 'attention'=>'#c36b09', 'working'=>'#0d9877',
    'figure'=>'#f5f5f5', 'split'=>'#e2e9e6', 'split-hover'=>'#92bcae', 'backdrop'=>'#17353366',
    'fleet-text'=>'#17364a', 'fleet-line'=>'#b9cbc9'
  }.freeze

  DARK = {
    'page'=>'#172322', 'text'=>'#e2ebe8', 'muted'=>'#a3b6b1', 'chrome'=>'#1c2a29', 'sunken'=>'#1f2e2c',
    'line'=>'#31433f', 'field-line'=>'#48605a', 'hover'=>'#2a3e3a', 'tint'=>'#21403a',
    'active'=>'#25493f', 'active-text'=>'#b4e6d6', 'active-line'=>'#3a6a5d',
    'accent'=>'#7fd1ba', 'primary'=>'#1b7863', 'primary-hover'=>'#17685a', 'on-primary'=>'#ffffff', 'focus'=>'#5cc4a9',
    'warn-bg'=>'#40311a', 'warn-text'=>'#f3c583', 'warn-line'=>'#68502a', 'warn-hover'=>'#513e20', 'flash'=>'#5a4720',
    'danger-bg'=>'#472a20', 'danger-text'=>'#f4b196', 'danger'=>'#a8502f',
    'masthead'=>'#0f2b29', 'masthead-text'=>'#ffffff', 'masthead-hover'=>'#265853', 'masthead-line'=>'#4d766f',
    'dot'=>'#7c8f8b', 'attention'=>'#e59a3c', 'working'=>'#35c29d',
    'figure'=>'#1f2e2c', 'split'=>'#273734', 'split-hover'=>'#4a7d70', 'backdrop'=>'#00000099',
    'fleet-text'=>'#e2ebe8', 'fleet-line'=>'#48605a'
  }.freeze

  # Based on Nord by Sven Greb. Some shades are adjusted to keep text readable.
  NORD = {
    'page'=>'#2e3440', 'text'=>'#eceff4', 'muted'=>'#b8c2d3', 'chrome'=>'#333a47', 'sunken'=>'#3b4252',
    'line'=>'#434c5e', 'field-line'=>'#66728a', 'hover'=>'#434c5e', 'tint'=>'#3b4a5b',
    'active'=>'#3f4f65', 'active-text'=>'#cfe6ee', 'active-line'=>'#5e81ac',
    'accent'=>'#8fc6d6', 'primary'=>'#4c6f9a', 'primary-hover'=>'#426189', 'on-primary'=>'#ffffff', 'focus'=>'#88c0d0',
    'warn-bg'=>'#4d4738', 'warn-text'=>'#ebcb8b', 'warn-line'=>'#7a6c49', 'warn-hover'=>'#585140', 'flash'=>'#665c40',
    'danger-bg'=>'#513a44', 'danger-text'=>'#f0b3b8', 'danger'=>'#a94f59',
    'masthead'=>'#242933', 'masthead-text'=>'#eceff4', 'masthead-hover'=>'#434c5e', 'masthead-line'=>'#66728a',
    'dot'=>'#8390a6', 'attention'=>'#ebcb8b', 'working'=>'#a3be8c',
    'figure'=>'#3b4252', 'split'=>'#3b4252', 'split-hover'=>'#5e81ac', 'backdrop'=>'#00000080',
    'fleet-text'=>'#eceff4', 'fleet-line'=>'#66728a'
  }.freeze

  # Based on Solarized by Ethan Schoonover, with stronger text and accents.
  SOLARIZED_LIGHT = {
    'page'=>'#fdf6e3', 'text'=>'#073642', 'muted'=>'#4c6067', 'chrome'=>'#f7f0dc', 'sunken'=>'#eee8d5',
    'line'=>'#ddd6c1', 'field-line'=>'#b5b7a8', 'hover'=>'#e8e1cb', 'tint'=>'#e4e8da',
    'active'=>'#d9e3dc', 'active-text'=>'#0f4c75', 'active-line'=>'#a9c4cc',
    'accent'=>'#1a5f91', 'primary'=>'#1f6ea8', 'primary-hover'=>'#195c8d', 'on-primary'=>'#ffffff', 'focus'=>'#268bd2',
    'warn-bg'=>'#f7e6b8', 'warn-text'=>'#735200', 'warn-line'=>'#dfc67c', 'warn-hover'=>'#f2dda3', 'flash'=>'#f5dd95',
    'danger-bg'=>'#f8dccb', 'danger-text'=>'#a02c10', 'danger'=>'#b83a17',
    'masthead'=>'#073642', 'masthead-text'=>'#fdf6e3', 'masthead-hover'=>'#14505f', 'masthead-line'=>'#586e75',
    'dot'=>'#93a1a1', 'attention'=>'#8f5e00', 'working'=>'#2aa198',
    'figure'=>'#eee8d5', 'split'=>'#eee8d5', 'split-hover'=>'#93b8c4', 'backdrop'=>'#07364266',
    'fleet-text'=>'#073642', 'fleet-line'=>'#b5b7a8'
  }.freeze

  SOLARIZED_DARK = {
    'page'=>'#002b36', 'text'=>'#eee8d5', 'muted'=>'#a9b8b8', 'chrome'=>'#04313d', 'sunken'=>'#073642',
    'line'=>'#164653', 'field-line'=>'#45636b', 'hover'=>'#0f4350', 'tint'=>'#0a4050',
    'active'=>'#104a5e', 'active-text'=>'#cbe6f5', 'active-line'=>'#2f7396',
    'accent'=>'#74bbea', 'primary'=>'#1f6ea8', 'primary-hover'=>'#195c8d', 'on-primary'=>'#ffffff', 'focus'=>'#4aa3dd',
    'warn-bg'=>'#33390f', 'warn-text'=>'#e8c65a', 'warn-line'=>'#6b6420', 'warn-hover'=>'#404614', 'flash'=>'#4f5215',
    'danger-bg'=>'#46262a', 'danger-text'=>'#f5a899', 'danger'=>'#b83a17',
    'masthead'=>'#001f27', 'masthead-text'=>'#fdf6e3', 'masthead-hover'=>'#0f4350', 'masthead-line'=>'#45636b',
    'dot'=>'#839496', 'attention'=>'#d9a520', 'working'=>'#3fbdb2',
    'figure'=>'#073642', 'split'=>'#0b3d4a', 'split-hover'=>'#2f7396', 'backdrop'=>'#00000099',
    'fleet-text'=>'#eee8d5', 'fleet-line'=>'#45636b'
  }.freeze

  # Adapted from the Ink terminal theme in the Herdr app, Apache License 2.0.
  # Panels, buttons and warnings use added shades.
  INK = {
    'page'=>'#111720', 'text'=>'#cdd6e4', 'muted'=>'#9dacc0', 'chrome'=>'#161d28', 'sunken'=>'#1a2330',
    'line'=>'#2a3544', 'field-line'=>'#4b586b', 'hover'=>'#243143', 'tint'=>'#1f3046',
    'active'=>'#283b56', 'active-text'=>'#cfe0fb', 'active-line'=>'#4a678f',
    'accent'=>'#91b6ee', 'primary'=>'#3f66a3', 'primary-hover'=>'#365a91', 'on-primary'=>'#ffffff', 'focus'=>'#91b6ee',
    'warn-bg'=>'#3a3120', 'warn-text'=>'#edd39c', 'warn-line'=>'#665635', 'warn-hover'=>'#4a3e28', 'flash'=>'#54462a',
    'danger-bg'=>'#42262f', 'danger-text'=>'#f5a5b2', 'danger'=>'#a8485a',
    'masthead'=>'#0b1018', 'masthead-text'=>'#f0f5fc', 'masthead-hover'=>'#243143', 'masthead-line'=>'#4b586b',
    'dot'=>'#7f91a7', 'attention'=>'#d9be82', 'working'=>'#89c5aa',
    'figure'=>'#1a2330', 'split'=>'#1f2937', 'split-hover'=>'#4a678f', 'backdrop'=>'#00000099',
    'fleet-text'=>'#cdd6e4', 'fleet-line'=>'#4b586b'
  }.freeze

  # Each theme names the terminal theme that Default selects. Light keeps the dark
  # terminal the app has always had, so Match system has the same one either way.
  APP = {
    'system'=>{label: 'Match system', terminal: 'Red Leader'},
    'light'=>{label: 'Light (default)', palette: LIGHT, terminal: 'Red Leader'},
    'dark'=>{label: 'Dark', palette: DARK, terminal: 'Red Leader'},
    'nord'=>{label: 'Nord', palette: NORD, terminal: 'Nord'},
    'ink'=>{label: 'Ink', palette: INK, terminal: 'Ink'},
    'solarized-light'=>{label: 'Solarized Light', palette: SOLARIZED_LIGHT, terminal: 'Solarized Light'},
    'solarized-dark'=>{label: 'Solarized Dark', palette: SOLARIZED_DARK, terminal: 'Solarized Dark'}
  }.freeze
  PALETTES = APP.filter_map { |name, theme| [name, theme[:palette]] if theme[:palette] }.to_h.freeze
  TERMINAL = JSON.parse(File.read(File.join(__dir__, '../vendor/assets/terminal-themes.json'))).freeze

  def self.css
    ":root{color-scheme:light;#{variables(LIGHT)}}\n" +
      rules { |scope, palette| "#{scope}{color-scheme:#{scheme(palette)};#{variables(palette)}}" }
  end

  # Yields a selector and palette for every theme but Light, the default.
  # Match system is Light until macOS asks for dark.
  def self.rules
    PALETTES.except('light').map { |name, palette| yield(":root[data-theme=#{name}]", palette) + "\n" }.join +
      "@media (prefers-color-scheme:dark){#{yield(':root[data-theme=system]', DARK)}}\n"
  end

  def self.syntax_css
    Rouge::Themes::Github.render(scope: '.highlight') + rules do |scope, palette|
      code = "#{scope} .highlight"
      Rouge::Themes::Github.mode(scheme(palette).to_sym).render(scope: code) +
        "#{code},#{code} .w{background-color:var(--page)}#{code}{outline:1px solid var(--line)}" +
        readable(code, 'muted', %w[c ch cd cm cp cpf c1 cs gl gt]) + readable(code, 'accent', %w[gh gu]) +
        readable(code, 'danger-text', %w[gr])
    end
  end

  # GitHub's comments and headings are too faint on some of these pages.
  def self.readable(code, color, tokens)
    "#{tokens.map { |token| "#{code} .#{token}" }.join(',')}{color:var(--#{color})}"
  end
  private_class_method :readable

  # StreamWeaver and SlimGraphR read their own variable names. Light keeps
  # the colors those libraries ship with.
  STREAM_WEAVER = {
    'text'=>%w[text color-text], 'muted'=>%w[text-dim color-text-dim color-text-muted color-text-light],
    'line'=>%w[border color-border], 'field-line'=>%w[color-border-strong], 'page'=>%w[surface color-bg color-bg-card],
    'sunken'=>%w[surface-elevated color-bg-elevated], 'hover'=>%w[color-bg-hover], 'focus'=>%w[color-border-focus],
    'accent'=>%w[accent info status-info color-primary color-accent color-link], 'working'=>%w[success status-success],
    'warn-text'=>%w[warning status-warning], 'danger-text'=>%w[error status-error]
  }.freeze
  DIAGRAM = {
    'figure'=>%w[paper high-chevron-label], 'hover'=>%w[secondary], 'text'=>%w[ink high-chevron-a], 'muted'=>%w[muted high-chevron-b],
    'field-line'=>%w[rule], 'accent'=>%w[link], 'attention'=>%w[accent], 'warn-bg'=>%w[tint]
  }.freeze

  # Dark pages use SlimGraphR's own dark colors. Its light ones are too faint on
  # a tinted page, so those are deeper here.
  CONCERNS = {
    'dark'=>{'security'=>'#ff9a92', 'quality'=>'#9fc9ed', 'product'=>'#b8d375', 'analysis'=>'#f0ce68'},
    'light'=>{'security'=>'#a02c10', 'quality'=>'#1a5f91', 'product'=>'#4f6410', 'analysis'=>'#735200'}
  }.freeze

  def self.canvas_css
    rules do |scope, palette|
      concerns = CONCERNS.fetch(scheme(palette)).map { |name, color| "--sgr-concern-#{name}:#{color}" }.join(';')
      "#{scope}{#{aliases('sw', STREAM_WEAVER)}}#{scope} svg.sgr-diagram{#{aliases('sgr', DIAGRAM)};#{concerns}}"
    end
  end

  def self.aliases(prefix, names)
    names.flat_map { |color, uses| uses.map { |use| "--#{prefix}-#{use}:var(--#{color})" } }.join(';')
  end
  private_class_method :aliases

  def self.scheme(palette) = palette['page'][1, 2].hex > 128 ? 'light' : 'dark'

  # Also guards the page against a hand-edited preferences file.
  def self.name(value) = APP.key?(value) ? value : 'light'

  def self.app_options
    APP.map do |name, theme|
      %(<option value="#{name}" data-terminal="#{theme[:terminal]}">#{theme[:label]}</option>)
    end.join
  end

  def self.terminal?(name) = name == 'Default' || TERMINAL.key?(name)
  def self.terminal_options = ['Default', *TERMINAL.keys].map { |name| %(<option value="#{name}">#{name}</option>) }.join

  def self.variables(palette) = palette.map { |name, color| "--#{name}:#{color}" }.join(';')
  private_class_method :variables
end
