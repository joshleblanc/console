# Console::Style -- the console's visual tokens, type scale and themes.
#
# Every draw helper takes its defaults from this table, so a cart restyles the
# whole console by changing tokens here rather than by editing call sites:
#
#   Style.set :accent, :accent2                     # one token
#   Style.configure radius: 10, surface: :panel_hi  # several
#   Style.theme :paper                              # a whole named set
#   Style.with(radius: 0) { draw.panel r }          # scoped, restores itself
#
# The type scale is the part that decides how a cart's text looks. Carts ask
# for a role, not for pixels:
#
#   draw.text 'PAUSED', x: 640, y: 360, role: :display
#   draw.text 'hull',   x: 40,  y: 690, role: :body
#
#   role      px  track   use
#   display   64    2     title screens, score -- nothing on a gameplay screen
#   title     40    1     screen and dialog headings
#   heading   28    1     panel titles, section breaks
#   body      20    0     the default: anything a player reads
#   small     17    0     secondary and dense readouts
#   caption   14    2     tracked caps furniture (a label above a value)
#
# The ramp is sized for a 1280x720 desktop window: body text at 20px fills a
# normal panel at 1.0x, and the steps above it are about 1.4x apart, so
# hierarchy is visible at arm's length without the screen turning into a
# poster.
#
# Two fonts ship with the console, and ./bin/publish-cart copies both into a
# published build because DragonRuby reads fonts from the game root only:
#
#   font.ttf   the proportional face, and the default for text
#   tiny.ttf   the mono face, for numbers and terminals (token :font_mono)
#
# The theme table is deliberately small: a theme names a look, it does not
# file away a cart's whole visual language. Anything a cart changes for one
# widget is done with Style.with, not with a new theme.
module Console
  module Style
    extend self

    # Every token the helpers read, and its default. A cart may add keys of
    # its own -- they are just data -- but these are the ones the console
    # knows about.
    DEFAULTS = {
      # type
      font: 'font.ttf',
      font_mono: 'tiny.ttf',
      size_enum: 0,
      size_px: nil,
      # ink and surfaces
      text: :text,
      muted: :muted,
      panel: :panel,
      panel_d: :panel_d,
      panel_hi: :panel_hi,
      border: :border,
      edge: :edge,
      selection: :selection,
      accent: :accent,
      accent2: :accent2,
      surface: :panel,
      surface_raised: :panel_hi,
      on_surface: :text,
      shadow: true,
      # geometry and targets
      pad: 6,
      row_h: 34,
      row_gap: 6,
      radius: 6,
      elevation: { low: 2, mid: 6, high: 12 },
      # Desktop pointer targets in pixels, not phone tap targets.
      target: { pointer: 40, primary: 52 }
    }

    # The type scale. track is letter spacing in pixels, applied by draw.text
    # when the role (or an explicit track:) asks for it.
    TYPE = {
      display: { px: 64, track: 2 },
      title:   { px: 40, track: 1 },
      heading: { px: 28, track: 1 },
      body:    { px: 20, track: 0 },
      small:   { px: 17, track: 0 },
      caption: { px: 14, track: 2 }
    }

    # Named token sets. :default is the base look and applies nothing, so
    # Style.theme(:default) is the same thing as Style.reset!.
    THEMES = {
      default: {},
      # Light: a paper surface with dark ink. The ramp and the geometry are
      # untouched, so switching a screen between :default and :paper cannot
      # move a single element -- only its colour.
      paper: {
        surface: :text,
        surface_raised: :white,
        on_surface: :dark,
        panel: :text,
        panel_d: :white,
        panel_hi: :white,
        text: :dark,
        muted: :gray,
        border: :muted,
        edge: :white,
        selection: :panel_hi
      },
      # Dense: the same screen holding more rows. The ramp drops about one
      # step and the targets tighten, but nothing goes under the 14px caption
      # floor or the 36px pointer target.
      compact: {
        radius: 4,
        target: { pointer: 36, primary: 46 },
        type: {
          display: { px: 48, track: 2 },
          title:   { px: 32, track: 1 },
          heading: { px: 24, track: 1 },
          body:    { px: 18, track: 0 },
          small:   { px: 16, track: 0 },
          caption: { px: 14, track: 2 }
        }
      }
    }

    # Read one token. Hashes come back as copies, so a caller that mutates
    # what it got cannot corrupt the table for the rest of the frame.
    def get(key)
      value = @values[key]
      value.is_a?(Hash) ? value.dup : value
    end

    def set(key, value)
      @values[key] = value
      value
    end

    # Several tokens at once, plus the ramp:
    #
    #   Style.configure radius: 10, type: { title: { px: 44, track: 1 } }
    def configure(tokens = {})
      copy = tokens.dup
      overrides = copy.delete :type
      copy.each { |k, v| @values[k] = v }
      @type = merge_type_table @type, overrides
      self
    end

    # Run a block with tokens temporarily overridden, then put them back --
    # including when the block raises. This is how a cart styles one widget
    # without changing the screen around it:
    #
    #   Style.with(surface: :panel_hi, radius: 0) do
    #     draw.panel x: 20, y: 20, w: 240, h: 80
    #   end
    def with(tokens = {})
      saved_values = @values
      saved_type = @type
      begin
        @values = @values.merge(tokens)
        overrides = @values.delete :type
        @type = merge_type_table @type, overrides
        yield self
      ensure
        @values = saved_values
        @type = saved_type
      end
    end

    # Back to DEFAULTS and the base ramp. Console.boot calls this, so a cart
    # cannot leak tokens (or a theme) into the next boot.
    def reset!
      @values = DEFAULTS.dup
      @type = default_type
      @theme = :default
      self
    end

    # Apply a named theme. An unknown name warns and leaves the tokens
    # alone, rather than booting a cart in a look that silently is not there.
    def theme(name)
      return current_theme if name.nil?
      key = name.to_s.to_sym
      spec = THEMES[key]
      if spec.nil?
        # Console.warn, not Kernel#warn: this module is extended onto itself,
        # so a bare `warn` here is looked up on a Module and does not exist.
        Console.warn "no theme named #{name} (have: #{THEMES.keys.join(', ')})" if Console.respond_to?(:warn)
        return nil
      end
      reset!
      @theme = key
      configure spec
      key
    end

    def current_theme
      @theme
    end

    # The type scale entry for a role, as { px:, track: }. An unknown role
    # falls back to :body instead of drawing at whatever DragonRuby defaults
    # to.
    def type(role = :body)
      spec = @type[role.to_sym] || @type[:body]
      { px: spec[:px], track: spec[:track] }
    end

    # Change one role's step (a theme does the same thing through :type):
    #
    #   Style.set_type :title, px: 44, track: 1
    def set_type(role, options = {})
      current = type role
      spec = { px: options[:px] || current[:px],
               track: options[:track].nil? ? current[:track] : options[:track] }
      @type[role.to_sym] = spec
      spec
    end

    # Every role in the ramp, biggest first -- for docs, tests and tools.
    def roles
      @type.keys
    end

    private

    # A fresh copy of the ramp, so set_type on one boot cannot drift another.
    def default_type
      table = {}
      TYPE.each { |role, spec| table[role] = spec.dup }
      table
    end

    # Merge a role => { px:, track: } table over the current ramp. Both keys
    # are optional per role, so a theme changes one step without restating
    # the whole scale. Track 0 is meaningful, which is why it is tested for
    # nil rather than for truthiness.
    def merge_type_table(base, overrides)
      return base if overrides.nil?
      table = {}
      base.each { |role, spec| table[role] = spec.dup }
      overrides.each do |role, spec|
        current = table[role.to_sym] || { px: TYPE[:body][:px], track: 0 }
        table[role.to_sym] = { px: spec[:px] || current[:px],
                               track: spec[:track].nil? ? current[:track] : spec[:track] }
      end
      table
    end

    reset!
  end
end

# A cart talks to the token table as `Style` -- the same name the library uses
# internally -- because the alternative is every cart writing
# `Console::Style.get :accent` and getting the namespace wrong once a file.
# This is one alias, not a second table: Console::Style is the only copy.
Style = Console::Style
