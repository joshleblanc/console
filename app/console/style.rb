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
#   role      px  track  weight    use
#   display   104   3    bold      title screens, a wordmark, a score that IS
#                                  the screen -- about 8% of the screen width
#   title     64    1    bold      screen and dialog headings
#   heading   42    1    bold      panel titles, section breaks
#   body      26    0    regular   the default: anything a player reads,
#                                  about 2% of the screen width
#   small     21    0    regular   secondary and dense readouts
#   caption   17    2    regular   tracked caps furniture (a label above a
#                                  value)
#
# The ramp is sized for a 1280x720 desktop window. Body text at 26px is 2.0%
# of the screen width and a wordmark at 104px is 8.1%: large enough that a
# screen reads at arm's length, which is the difference between a game that
# looks designed and one that looks like a debug overlay.
#
# Roles carry a WEIGHT as well as a size, and the console ships a real pair:
#
#   font.ttf        Roboto Regular -- body, small, caption
#   font-bold.ttf   Roboto Bold    -- display, title, heading
#   font-migu.ttf   Migu 1M        -- opt-in, for CJK carts (token :font_cjk)
#   tiny.ttf        the mono face  -- columns of numbers (token :font_mono)
#
# DragonRuby has no font fallback: a glyph that is not in the face a label
# names renders as an empty box, which is why the Latin pair is the default
# and the CJK face is a token a cart opts into rather than the other way
# round. The OFL and IPA licence texts ship next to the fonts at the console
# root (OFL-roboto.txt, IPA-migu.txt).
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
      font_bold: 'font-bold.ttf',
      font_mono: 'tiny.ttf',
      font_cjk: 'font-migu.ttf',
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
      target: { pointer: 40, primary: 52 },
      # ui.button plays a hover, press and confirm sound unless a cart says
      # otherwise (per button with sound: false, or globally with this token).
      ui_sounds: true
    }

    # The type scale. track is letter spacing in pixels, applied by draw.text
    # when the role (or an explicit track:) asks for it; weight picks the face
    # from the pair the console ships.
    TYPE = {
      display: { px: 104, track: 3, weight: :bold },
      title:   { px: 64,  track: 1, weight: :bold },
      heading: { px: 42,  track: 1, weight: :bold },
      body:    { px: 26,  track: 0, weight: :regular },
      small:   { px: 21,  track: 0, weight: :regular },
      caption: { px: 17,  track: 2, weight: :regular }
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
      # step and the targets tighten, but nothing goes under the 16px caption
      # floor or the 36px pointer target.
      compact: {
        radius: 4,
        target: { pointer: 36, primary: 46 },
        type: {
          display: { px: 78, track: 2, weight: :bold },
          title:   { px: 48, track: 1, weight: :bold },
          heading: { px: 32, track: 1, weight: :bold },
          body:    { px: 22, track: 0, weight: :regular },
          small:   { px: 19, track: 0, weight: :regular },
          caption: { px: 16, track: 2, weight: :regular }
        }
      }
    }

    # Read one token. Hashes come back as copies, so a caller that mutates
    # what it got cannot corrupt the table for the rest of the frame.
    def get(key)
      if Console::Pixel.on? && Console::Pixel::TOKENS.key?(key)
        value = Console::Pixel.style key
        return value.is_a?(Hash) ? value.dup : value
      end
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

    # The type scale entry for a role, as { px:, track:, weight:, font: }.
    # An unknown role falls back to :body instead of drawing at whatever
    # DragonRuby defaults to.
    def type(role = :body)
      if Console::Pixel.on?
        spec = Console::Pixel::TYPE[role.to_sym] || Console::Pixel::TYPE[:body]
        weight = spec[:weight] || :regular
        return { px: spec[:px], track: spec[:track], weight: weight,
                 font: font_for(weight) }
      end
      spec = @type[role.to_sym] || @type[:body]
      weight = spec[:weight] || :regular
      { px: spec[:px], track: spec[:track], weight: weight,
        font: font_for(weight) }
    end

    # The face a weight names: :bold is the bold file of the pair, anything
    # else is the regular one. A cart that swaps :font for its own file gets
    # the console's bold face for the display roles unless it also sets
    # :font_bold.
    def font_for(weight)
      weight.to_s == 'bold' ? get(:font_bold) : get(:font)
    end

    # Change one role's step (a theme does the same thing through :type):
    #
    #   Style.set_type :title, px: 44, track: 1
    def set_type(role, options = {})
      current = type role
      spec = { px: options[:px] || current[:px],
               track: options[:track].nil? ? current[:track] : options[:track],
               weight: options[:weight] || current[:weight] }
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

    # Merge a role => { px:, track:, weight: } table over the current ramp.
    # Every key is optional per role, so a theme changes one step without
    # restating the whole scale. Track 0 is meaningful, which is why it is
    # tested for nil rather than for truthiness.
    def merge_type_table(base, overrides)
      return base if overrides.nil?
      table = {}
      base.each { |role, spec| table[role] = spec.dup }
      overrides.each do |role, spec|
        current = table[role.to_sym] ||
                  { px: TYPE[:body][:px], track: 0, weight: :regular }
        table[role.to_sym] = { px: spec[:px] || current[:px],
                               track: spec[:track].nil? ? current[:track] : spec[:track],
                               weight: spec[:weight] || current[:weight] }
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
