# Cart: widgets
#
# A gallery of everything the UI toolkit can draw, laid out from the top of
# the screen. Useful as a live reference while styling a cart.
#
#   ./bin/run --cart widgets
#
# Keyboard: TAB is not mapped, so use the arrow keys / dpad to move between
# rows, SPACE or gamepad A to activate, ESC to unfocus a slider.
TITLE = 'widget gallery'

class Widgets
  ITEMS = %w[one two three].freeze

  def setup
    auto_sprite :chip_tex, 12, 12, :accent2, :checker
    auto_sprite :orb, 20, 20, :good, :circle
    auto_sprite :crate, 20, 20, :warn, :frame

    @clicks = 0
    @slider_value = 40
    @toggles = { grid: true, trails: false, shake: true }
    @menu_index = 0
    @toggles.each do |key, value|
      ui_store["opt_#{key}"] = value unless ui_store.key?("opt_#{key}")
    end

    # A tween that runs forever, purely to show easing curves on screen.
    @tweening = true
    ui_store['gallery_slider'] = 40
  end

  def update
    @orbit = tick_count
    if input.pressed?(:accept)
      @clicks += 1
      sfx :click
    end
  end

  def render
    background :dark

    # --- header ----------------------------------------------------------
    draw.within strip(0, 80) do
      draw.text 'WIDGET GALLERY',
                place: { x: 0.02, y: 0.60, anchor_y: 0.5 },
                size_px: 30, color: :text
      draw.text 'the console toolkit',
                place: { x: 0.02, y: 0.26, anchor_y: 0.5 },
                size_px: 16, color: :muted
    end
    clicks_text = "#{@clicks} clicks"
    ct_w, ct_h = draw.measure(clicks_text)
    chip_w = ct_w + 12
    chip_h = ct_h + 12
    ui.chip x: screen[:w] - 24 - chip_w, y: 680 - (chip_h / 2.0),
            text: clicks_text, color: :accent
    draw.text 'F1 hud',
              x: screen[:w] - 20, y: top(16), anchor_x: 1.0,
              size_enum: -3, color: :muted

    indicators
    interactive
    chooser
    geometry
  end

  # Column one: read-only indicators.
  def indicators
    c = ui.panel x: 30, top: 104, w: 390, h: 416, title: 'INDICATORS',
                 pad: 16, title_h: 40
    # Start below the panel title, which is drawn at the panel's top edge.
    top = c[:y] + c[:h]

    put_row c, top - 15, 'bar'
    ui.bar x: c[:x], y: top - 48, w: c[:w], h: 20,
           value: 60, max: 100, color: :accent, border: true
    top -= 58

    put_row c, top - 15, 'bar with counts'
    ui.bar x: c[:x], y: top - 48, w: c[:w], h: 20,
           value: 24, max: 40, color: :good, text: 'hp', show_counts: true
    top -= 58

    put_row c, top - 15, 'pips'
    ui.pips x: c[:x], y: top - 42, w: 240, h: 14,
            value: 3, max: 5, color: :warn
    top -= 52

    put_row c, top - 15, 'label and chip'
    ui.label x: c[:x], y: top - 38, text: 'a label'
    ui.chip x: c[:x] + 110, y: top - 54, text: 'a chip'
    top -= 50

    ui.stat_row x: c[:x], y: top - 36, w: c[:w],
                text: 'Strength', value: 50, max: 100, base: 40,
                color: :good
    top -= 64

    put_row c, top - 15, 'generated textures'
    draw.sprite path: sprite(:chip_tex), x: c[:x], y: top - 50, w: 24, h: 24
    draw.sprite path: sprite(:orb),
                x: c[:x] + 40 + (Math.sin(@orbit * 0.05) * 10),
                y: top - 50, w: 24, h: 24
    draw.sprite path: sprite(:crate),
                x: c[:x] + 100, y: top - 50, w: 24, h: 24
  end

  # Column two: things you can press, toggle and drag.
  def interactive
    c = ui.panel x: 440, top: 104, w: 390, h: 416, title: 'INTERACTIVE',
                 pad: 16, title_h: 40
    top = c[:y] + c[:h]

    bw = (c[:w] - 12) / 2
    b = ui.button x: c[:x], y: top - 54, w: bw, h: 46,
                  text: 'PRESS ME', id: 'press'
    ui.button x: c[:x] + bw + 12, y: top - 54, w: bw, h: 46,
              text: 'OFF', id: 'off', disabled: true
    ui.button x: c[:x], y: top - 110, w: c[:w], h: 44,
              text: b[:clicked] ? 'THANKS!' : 'WIDE BUTTON', id: 'wide'

    cy = top - 140
    @toggles.keys.each do |key|
      ui.checkbox x: c[:x], y: cy - 24, key: "opt_#{key}", text: key.to_s
      cy -= 30
    end

    sl = ui.slider x: c[:x], y: cy - 40, w: c[:w] - 70, h: 26,
                   key: 'gallery_slider', min: 0, max: 100, step: 5,
                   value: @slider_value
    @slider_value = sl[:value]
    draw.text "value: #{@slider_value}",
              x: c[:x], y: cy - 64, color: :text, size_px: 16
    draw.text sl[:focused] ? 'arrows adjust, ESC unfocuses' : 'click to focus',
              x: c[:x], y: cy - 78,
              color: (sl[:focused] ? :accent : :muted), size_px: 14
    draw.text 'hover a button: it lifts',
              x: c[:x], y: cy - 96, color: :muted, size_px: 14
  end

  # Column three: the keyboard/gamepad navigable menu.
  def chooser
    c = ui.panel x: 850, top: 104, w: 400, h: 416, title: 'MENU',
                 pad: 16, title_h: 40
    draw.text 'arrows / dpad to move', x: c[:x], y: c[:y] + c[:h] - 16,
              color: :muted, size_px: 14
    draw.text 'space / A to pick', x: c[:x], y: c[:y] + c[:h] - 32,
              color: :muted, size_px: 14
    m = ui.menu x: c[:x], y: c[:y] + 56, w: c[:w], items: ITEMS,
                key: 'gallery_menu', row_h: 48, gap: 10
    @menu_index = m[:index]
    draw.text "clicked: #{m[:clicked] || '-'}",
              x: c[:x], y: c[:y] + 228, color: :good, size_px: 14
    draw.text "selected: #{ITEMS[@menu_index] || '-'}",
              x: c[:x], y: c[:y] + 252, size_px: 20, color: :text
  end

  # Bottom strip: bounds-relative layout plus the easing curves.
  def geometry
    geo = ui.panel x: 30, top: 540, w: 1220, h: 150, title: 'GEOMETRY',
                   pad: 16, title_h: 40
    draw.within geo do
      draw.text 'draw.within(bounds):',
                x: geo[:x], y: geo[:y] + geo[:h] - 16,
                size_px: 14, color: :muted
      cells = draw.grid x: geo[:x], y: geo[:y] + 26, w: geo[:w] * 0.30,
                        h: 22, cols: 6, rows: 3, color: :accent
      draw.text "#{cells.size} cells from cols: and rows:",
                x: geo[:x], y: geo[:y] + 4, size_px: 16, color: :text
      draw.text 'easing curves:',
                x: geo[:x] + geo[:w] * 0.40, y: geo[:y] + geo[:h] - 16,
                size_px: 14, color: :muted
      easing_strip
    end
  end

  # A small caption above a widget, positioned from the panel's bottom edge.
  def put_row(c, row, caption)
    draw.text caption, x: c[:x], y: row, color: :muted, size_px: 14
  end

  # A row of squares rising under each easing curve, so the shapes are visible
  # rather than merely asserted.
  def easing_strip
    names = %i[linear in out in_out smooth elastic bounce]
    # Laid out inside the GEOMETRY panel's own bounds, so it cannot overflow.
    base = draw.bounds
    inner = inset({ x: base[:x] + (base[:w] * 0.40), y: base[:y] + 8,
                    w: base[:w] * 0.58, h: base[:h] - 26 }, 4)
    slot = inner[:w] / names.size
    p = tick_count % 60 / 60.0
    names.each_with_index do |name, i|
      fn = Console::Tween::EASINGS[name]
      h = fn.call(p) * (inner[:h] - 16)
      bx = inner[:x] + (i * slot)
      draw.rect x: bx, y: inner[:y], w: slot - 8, h: inner[:h] - 12,
                 color: :panel_d
      draw.rect x: bx, y: inner[:y], w: slot - 8, h: h, color: :accent
      draw.text name.to_s, x: bx, y: inner[:y] + inner[:h] - 10,
                size_px: 12, color: :muted
    end
  end
end
