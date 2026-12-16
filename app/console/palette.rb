# Console::Palette -- named colors.
#
# Every draw helper defaults its colors from this table, so a cart can restyle
# the whole console by changing a colour here instead of touching call sites.
# The tokens the helpers read (surfaces, accents, ink) live one level up in
# Console::Style -- see app/console/style.rb; these are the colours they name.
#
# The dark surfaces are a real ladder, not one flat grey with three tints.
# The four surfaces a cart stacks read as four steps, each at least 1.6:1
# away from the one below it (WCAG contrast, see Palette.contrast), which is
# what makes a panel read as sitting ON the backdrop instead of being a
# rectangle drawn on it:
#
#   :dark      the backdrop the console paints behind a cart
#   :panel     1.69:1 over :dark      the surface: a panel, a button at rest
#   :panel_hi  1.76:1 over :panel     the raised surface: hover, a card on a card
#   :border    1.78:1 over :panel_hi  the line around a surface
#
# :panel_d is deliberately not part of that chain: it is the inset tint used
# INSIDE a surface (a chip on a panel, a bar track, a title plate), so it
# only has to differ from the surface it sits in.
#
# Palette.contrast(:dark, :panel), Palette.contrast(:panel, :panel_hi) and
# Palette.contrast(:panel_hi, :border) are asserted in the self test, so a
# future tweak that flattens the ladder fails the build instead of shipping.
module Console
  module Palette
    extend self

    COLORS = {
      black:   [0, 0, 0],
      white:   [255, 255, 255],
      gray:    [128, 128, 128],
      dark:    [9, 10, 19],
      panel:   [50, 55, 80],
      panel_d: [26, 29, 46],
      panel_hi: [82, 91, 128],
      accent:  [96, 200, 255],
      accent2: [255, 176, 64],
      good:    [96, 220, 140],
      warn:    [255, 200, 72],
      bad:     [255, 88, 88],
      text:    [236, 240, 248],
      muted:   [184, 191, 209],
      border:  [118, 131, 176],
      edge:    [150, 165, 208],
      selection: [40, 74, 104],
      shadow:  [0, 0, 0, 160]
    }

    # Resolve a color given as a symbol, [r,g,b], [r,g,b,a], or {r:,g:,b:,a:}.
    # Returns a hash ready to merge into a primitive.
    def to_hash(color, alpha = nil)
      # In pixel mode every colour -- tokens included -- comes from the
      # sixteen-colour pixel palette, so a cart cannot end up with panels and
      # sprites in two different palettes.
      rgb = Console::Pixel.on? ? Console::Pixel.rgb(color) : nil
      rgb = legacy_rgb(color) if rgb.nil?
      a = alpha
      a = rgb[3] if a.nil? && rgb.size > 3
      h = { r: rgb[0], g: rgb[1], b: rgb[2] }
      h[:a] = a if a
      h
    end

    # The pre-pixel colour table: a symbol, an [r,g,b] / [r,g,b,a] array or a
    # {r:,g:,b:,a:} hash.
    def legacy_rgb(color)
      rgb = if color.is_a?(Symbol)
              COLORS[color] || COLORS[:white]
            elsif color.is_a?(Array)
              color
            elsif color.is_a?(Hash)
              c = [color[:r] || 255, color[:g] || 255, color[:b] || 255]
              c << color[:a] if color[:a]
              c
            else
              COLORS[:white]
            end
      rgb
    end

    # Convenience for the common "give me an [r, g, b]" case.
    def to_a(color)
      h = to_hash color
      [h[:r], h[:g], h[:b]]
    end

    # --- contrast ---------------------------------------------------------

    # One sRGB channel as linear light, per the WCAG 2.x definition.
    def channel(value)
      c = value.to_f / 255.0
      c <= 0.04045 ? c / 12.92 : ((c + 0.055) / 1.055) ** 2.4
    end

    # WCAG relative luminance, 0.0 (black) to 1.0 (white).
    def luminance(color)
      h = to_hash color
      (0.2126 * channel(h[:r])) +
        (0.7152 * channel(h[:g])) +
        (0.0722 * channel(h[:b]))
    end

    # The WCAG contrast ratio between two colours: 1.0 for two identical
    # colours, 21.0 for black on white. Surfaces a cart stacks on each other
    # should differ by at least 1.6, or the stack reads as one flat shape.
    def contrast(a, b)
      la = luminance a
      lb = luminance b
      hi = la > lb ? la : lb
      lo = la > lb ? lb : la
      (hi + 0.05) / (lo + 0.05)
    end
  end
end
