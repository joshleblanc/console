# Console::UI -- immediate-mode widgets.
#
# Widgets are described as data and drawn through Console::Draw. There is no
# retained widget tree: you ask for a widget, it draws itself and reports its
# state. That keeps the API small and keeps a prototype's UI readable top to
# bottom.
#
#   b = ui.button x: 40, y: 300, w: 200, h: 44, text: 'START'
#   goto :play if b[:clicked]
#
#   ui.panel x: 20, y: 20, w: 260, h: 120, title: 'STATS'
#   ui.bar x: 40, y: 60, w: 200, value: hp, max: max_hp
#   ui.label x: 40, y: 100, text: "HP: #{hp}"
#
# Every widget takes ONE options hash and returns a Hash describing what
# happened (at least :rect, plus :hover/:clicked/:value/:index as relevant).
# One hash per widget is not just style: mruby binds a trailing `key: value`
# list to the FIRST optional parameter of a method, so multi-parameter widget
# signatures silently swallow their geometry. One hash sidesteps that entirely
# and matches the draw.* helpers.
#
# Widgets are keyboard/gamepad navigable by default: hold a pointer over a
# button (or press direction keys on a menu) and :accept activates it.
module Console
  class UI
    attr_reader :console

    # Ticks a button state takes to ease to its new look. Short enough to
    # read as instant response, long enough to see the motion.
    MOTION_TICKS = 8

    def initialize(console)
      @console = console
      @motion = {}
    end

    def draw
      @console.draw
    end

    def input
      @console.input
    end

    def store
      @console.ui_store
    end

    # Per-widget eased state values, advanced from the engine clock. Keeping
    # them out of the cart-facing store means a cart's own keys can never
    # collide with the motion records. A widget first seen starts at rest, so
    # a state that is already active animates in over MOTION_TICKS frames
    # instead of popping.
    def advance_motion(key, hover_t, press_t, focus_t)
      @motion ||= {}
      rec = @motion[key]
      now = Kernel.tick_count
      unless rec
        rec = { h: 0.0, p: 0.0, f: 0.0, at: now }
        @motion[key] = rec
        return rec
      end
      dt = now - rec[:at]
      rec[:at] = now
      if dt > 0
        step = dt.to_f / MOTION_TICKS
        step = 1.0 if step > 1.0
        rec[:h] = approach_value rec[:h], hover_t, step
        rec[:p] = approach_value rec[:p], press_t, step
        rec[:f] = approach_value rec[:f], focus_t, step
      end
      rec
    end

    # Mix two colours; t is 0 for the first and 1 for the second.
    def blend(a, b, t)
      ca = Palette.to_hash a
      cb = Palette.to_hash b
      rgb = [((ca[:r] * (1 - t)) + (cb[:r] * t)).to_i,
             ((ca[:g] * (1 - t)) + (cb[:g] * t)).to_i,
             ((ca[:b] * (1 - t)) + (cb[:b] * t)).to_i]
      # Pixel mode: a blended tint snaps to the nearest palette colour, so a
      # hover or pressed state is still one of the sixteen.
      return Console::Pixel.nearest(rgb) if Console::Pixel.on?
      { r: rgb[0], g: rgb[1], b: rgb[2] }
    end

    # A tint for a control state. Outside pixel mode it is blend; in pixel
    # mode it never snaps back to the colour it tints, so a hover or a press
    # is always a different swatch from the resting state.
    def state_tint(base, toward, t)
      return blend(base, toward, t) unless Console::Pixel.on?
      Console::Pixel.tint base, toward, t
    end

    # The console's built-in interface sounds, played on state EDGES only: a
    # button held under the pointer for a second must not play a second time.
    # A cart gets hover, press and confirm feedback without registering a
    # sound or writing a line of audio code; `sound: false` on a button, or
    # Style.set(:ui_sounds, false), turns it off.
    def ui_sound(rec, hovered, pressed, clicked, enabled, disabled)
      return nil unless enabled && !disabled && Style.get(:ui_sounds)
      audio = @console.audio
      return nil if audio.nil?
      prev = rec[:snd]
      rec[:snd] = { h: hovered, p: pressed }
      return nil if prev.nil?
      if clicked
        audio.sfx :ui_confirm
      elsif pressed && !prev[:p]
        audio.sfx :ui_press
      elsif hovered && !prev[:h]
        audio.sfx :ui_hover
      end
      nil
    end

    def approach_value(current, target, step)
      d = target - current
      return target if d.abs <= 0.001
      v = d > 0 ? current + step : current - step
      return target if d > 0 && v > target
      return target if d < 0 && v < target
      v
    end

    # Test/debug hook: drop the motion records so the next frame starts from
    # rest.
    def reset_motion
      @motion = {}
      nil
    end

    # Resolve a widget's box from its options, honouring either `y:` (bottom-left
    # origin, DragonRuby's convention) or `top:` (distance from the top of the
    # screen, which is how UI is usually specified). Widgets use this so that
    # `top:` works everywhere consistently.
    def box(opts, w, h)
      x = opts[:x] || 0
      if opts[:top]
        Geom.anchored_top x, opts[:top], w, h, @console.logical_grid
      else
        { x: x, y: opts[:y] || 0, w: w, h: h }
      end
    end

    # Default interactive height, from the Style target token. A cart can
    # tighten every control with Style.configure(target: { pointer: ... }).
    def control_height(fallback = 36)
      target = Style.get(:target)
      return fallback unless target.is_a?(Hash)
      target[:pointer] || fallback
    end

    # Resolve a widget's corner radius: explicit option, else the Style token.
    def widget_radius(opts, fallback = nil)
      return opts.delete(:radius) if opts.key?(:radius)
      fallback.nil? ? Style.get(:radius) : fallback
    end

    # --- text -------------------------------------------------------------

    # A text label. Returns the measured rect. Passes role:, align:, scale:
    # and the rest of draw.text's options straight through.
    def label(options = {})
      opts = options.dup
      text = opts.delete(:text)
      text = '' if text.nil?
      draw.text text.to_s, opts
    end

    # A label with a rounded plate behind it, for HUD counters over a busy
    # background. Honours role:, scale: and the Style radius token.
    def chip(options = {})
      opts = options.dup
      text = opts.delete(:text).to_s
      bg = opts.delete(:bg) || Style.get(:panel_d)
      pad = opts.delete(:pad) || Style.get(:pad)
      border_color = opts.delete(:border_color) || Style.get(:border)
      radius = widget_radius(opts)
      shadow = opts.key?(:shadow) ? opts.delete(:shadow) : false
      elevation = opts.key?(:elevation) ? opts.delete(:elevation)
                                           : (shadow ? :mid : nil)
      tw, th = draw.measure_text(text, opts)
      w = tw + (pad * 2)
      h = th + (pad * 2)
      r = box(opts, w, h)
      draw.panel r.merge(color: bg, border_color: border_color,
                         radius: radius, elevation: elevation)
      tsp = opts.dup
      tsp.delete :x
      tsp.delete :y
      tsp.delete :top
      draw.text text, tsp.merge(x: r[:x] + pad, y: r[:y] + pad)
      r
    end

    # --- containers -------------------------------------------------------

    # A panel with an optional title bar. Returns the inner content rect.
    #
    # Surfaces are filled, rounded and elevated from the Style tokens by
    # default (radius, elevation, surface); pass radius: 0 / shadow: false for
    # the old flat look. The title accepts role: (or title_role:) and defaults
    # to the body step of the type ramp.
    def panel(options = {})
      opts = options.dup
      w = opts.delete(:w) || 0
      h = opts.delete(:h) || 0
      title = opts.delete(:title)
      title_h = opts.delete(:title_h) || 28
      pad = opts.delete(:pad) || Style.get(:pad)
      color = opts.delete(:color) || Style.get(:surface)
      alpha = opts.delete(:alpha)
      border_color = opts.delete(:border_color) || Style.get(:border)
      shadow = opts.key?(:shadow) ? opts.delete(:shadow) : Style.get(:shadow)
      accent = opts.delete(:accent)
      role = opts.delete(:role) || opts.delete(:title_role) || :body
      radius = widget_radius(opts)
      elevation = opts.key?(:elevation) ? opts.delete(:elevation)
                                        : (shadow ? :mid : nil)
      elevation = nil if alpha == 0
      r = box(opts, w, h)
      x = r[:x]
      y = r[:y]

      # The body is a 9-slice rounded surface; no corner is cut out of it.
      draw.panel r.merge(color: color, alpha: alpha,
                         border_color: border_color,
                         radius: radius, elevation: elevation)

      top = y + h
      if title
        plate = { x: x + 1, y: top - title_h + 1, w: w - 2, h: title_h - 2 }
        if plate[:w] > 0 && plate[:h] > 0
          draw.rect plate.merge(color: opts[:title_color] || Style.get(:panel_d),
                                alpha: alpha)
          unless accent == false
            sw = plate[:w] - 2 < 3 ? plate[:w] - 2 : 3
            strip = { x: x + 2, y: plate[:y] + 1, w: sw,
                      h: plate[:h] - 2 }
            if strip[:w] > 0 && strip[:h] > 0
              draw.rect strip.merge(color: accent || Style.get(:muted),
                                    alpha: alpha)
            end
          end
        end
        tx = x + pad + (accent == false ? 0 : 6)
        draw.text title, x: tx, y: top - (title_h / 2.0),
                  anchor_y: 0.5, color: Style.get(:on_surface),
                  alpha: alpha, role: role
        draw.rect x: x, y: top - title_h, w: w, h: 1,
                  color: Style.get(:border), alpha: alpha
        top -= title_h
      end

      # An accent rule along the top left.
      if accent
        rule = 32 < w ? 32 : w
        draw.rect x: x, y: y + h - 3, w: rule, h: 3, color: accent,
                  alpha: alpha
      end

      inner = Geom.inset({ x: x, y: y, w: w, h: h }, pad)
      inner[:h] = (top - pad) - inner[:y]
      inner
    end

    # --- indicators -------------------------------------------------------

    # A progress bar. Returns the rect, the fill width and a clamped fraction.
    def bar(options = {})
      opts = options.dup
      x = opts[:x] || 0
      y = opts[:y] || 0
      w = opts.delete(:w) || 100
      h = opts.delete(:h) || 18
      value = opts.delete(:value) || 0
      max = opts.delete(:max)
      max = value if max.nil?
      color = opts.delete(:color) || Style.get(:accent)
      bg = opts.delete(:bg) || Style.get(:panel_d)
      show_text = opts.delete(:text)
      show_counts = opts.delete(:show_counts)
      border = opts.delete(:border)
      role = opts.delete(:role)

      r = box(opts, w, h)
      x = r[:x]
      y = r[:y]
      fill = draw.bar r, value, max, color: color, bg: bg, border: border

      if show_text
        caption = show_text.is_a?(Symbol) ? show_text.to_s : show_text
        caption = "#{value}/#{max} #{caption}" if show_counts
        mspec = {}
        mspec[:role] = role if role
        tw, th = draw.measure_text(caption, mspec)
        pw = tw + 12
        ph = th + 6
        pw = w if pw > w
        ph = h if ph > h
        px = x + ((w - pw) / 2.0)
        py = y + ((h - ph) / 2.0)
        draw.rect x: px, y: py, w: pw, h: ph, color: Style.get(:panel_d)
        draw.text caption, x: px + (pw / 2.0), y: py + (ph / 2.0),
                  anchor_x: 0.5, anchor_y: 0.5, color: Style.get(:text),
                  role: role
      end

      { rect: r, fill: fill, perc: Geom.perc(value, max), max: max,
        value: value }
    end

    # Segmented meter: one cell per unit, filled up to `value`.
    def pips(options = {})
      opts = options.dup
      x = opts[:x] || 0
      y = opts[:y] || 0
      w = opts.delete(:w) || 100
      h = opts.delete(:h) || 14
      gap = opts.delete(:gap) || 3
      value = opts.delete(:value) || 0
      max = opts.delete(:max) || value
      count = max.to_i
      count = 1 if count < 1
      color = opts.delete(:color) || Style.get(:accent)
      off = opts.delete(:off_color) || Style.get(:panel_d)

      r = box(opts, w, h)
      x = r[:x]
      y = r[:y]
      cells = Geom.columns(r, count, gap)
      filled = value.to_i
      cells.each_with_index do |c, i|
        draw.rect c.merge(color: (i < filled ? color : off))
        if c[:w] > 2 && c[:h] > 2
          draw.border c.merge(color: Style.get(:border)), 1
          draw.rect x: c[:x] + 1, y: c[:y] + c[:h] - 2,
                    w: c[:w] - 2, h: 1,
                    color: Style.get(:edge), alpha: 80
        end
      end
      { rect: r, cells: cells, value: value }
    end

    # A slider bound to console UI state. Click to focus, then use left/right
    # (or the dpad) to adjust.
    def slider(options = {})
      opts = options.dup
      x = opts[:x] || 0
      y = opts[:y] || 0
      w = opts.delete(:w) || 160
      h = opts.delete(:h) || 24
      min = opts.delete(:min) || 0
      max = opts.delete(:max) || 100
      step = opts.delete(:step) || 5
      key = opts.delete(:key)
      color = opts.delete(:color) || Style.get(:accent)
      role = opts.delete(:role)

      r = box(opts, w, h)
      x = r[:x]
      y = r[:y]
      focus_key = key || "slider_#{x}_#{y}"
      focused = store[focus_key] ? true : false
      value = key ? (store[key] || min) : min
      value = value.clamp(min, max)

      track_rect = r
      if input.pointer_inside?(track_rect) && input.pointer_pressed?
        store[focus_key] = true
        focused = true
      elsif input.pressed?(:cancel)
        store.delete focus_key
        focused = false
      end

      changed = false
      if focused
        if input.pressed?(:right)
          value += step
          changed = true
        end
        if input.pressed?(:left)
          value -= step
          changed = true
        end
        value = value.clamp(min, max)
        store[key] = value if key
      end

      track_h = h < 8 ? h : 8
      track = { x: x, y: y + ((h - track_h) / 2.0), w: w, h: track_h }
      draw.rect track.merge(color: Style.get(:panel_d))
      if track[:w] > 2 && track[:h] > 2
        draw.rect x: track[:x], y: track[:y] + track[:h] - 1,
                  w: track[:w], h: 1,
                  color: Style.get(:dark), alpha: 130
        draw.rect x: track[:x], y: track[:y], w: track[:w], h: 1,
                  color: Style.get(:edge), alpha: 80
      end
      perc = Geom.perc(value - min, max - min)
      fill_x = track[:x] + 1
      avail_w = track[:w] - 2
      avail_h = track[:h] - 2
      if avail_w > 0 && avail_h > 0
        fw = avail_w * perc
        draw.rect x: fill_x, y: track[:y] + 1, w: fw, h: avail_h,
                  color: color if fw > 0
      end
      knob_w = w < 14 ? w : 14
      knob_x = x + ((w - knob_w) * perc)
      knob_h = h - 6
      knob_h = h if knob_h < 4
      ky = y + ((h - knob_h) / 2.0)
      kr = { x: knob_x, y: ky, w: knob_w, h: knob_h }
      if knob_w > 0 && knob_h > 0
        draw.rect x: knob_x + 2, y: ky - 3, w: knob_w, h: knob_h,
                  color: :black, alpha: 90
        draw.rect kr.merge(color: (focused ? :white : Style.get(:panel_hi)))
        if knob_w > 2 && knob_h > 2
          draw.rect x: knob_x + 1, y: ky + knob_h - 2,
                    w: knob_w - 2, h: 1,
                    color: Style.get(:edge), alpha: 100
        end
        if knob_w >= 6 && knob_h >= 10
          draw.rect x: knob_x + (knob_w / 2.0) - 1,
                    y: ky + (knob_h * 0.28), w: 2, h: knob_h * 0.44,
                    color: :dark
        end
        draw.border kr.merge(color: (focused ? Style.get(:accent)
                                              : Style.get(:border))), 1
      end
      draw.text value.to_s, x: x + w + 8, y: y + (h / 2.0), anchor_y: 0.5,
                color: Style.get(:muted), role: role

      { rect: track_rect, value: value, min: min, max: max,
        focused: focused, perc: perc, changed: changed }
    end

    # --- interactive ------------------------------------------------------

    # A button. `:clicked` is true on the frame it is activated, by pointer or
    # by :accept while focused.
    def button(options = {})
      opts = options.dup
      x = opts[:x] || 0
      y = opts[:y] || 0
      w = opts.delete(:w) || 120
      h = opts.delete(:h) || control_height
      text = opts.delete(:text) || ''
      id = opts.delete(:id) || text
      on_click = opts.delete(:on_click)
      # primary: true (or primary: :accent2 for a coloured one) is the main
      # action on a screen: an accent fill, dark ink and a soft glow, so it
      # cannot be mistaken for the secondary buttons beside it.
      primary_opt = opts.delete(:primary)
      primary = primary_opt ? true : false
      primary_color = primary_opt.is_a?(Symbol) ? primary_opt : Style.get(:accent)
      sound = opts.key?(:sound) ? (opts.delete(:sound) ? true : false) : true
      color = opts.delete(:color) || Style.get(:panel)
      active_color = opts.delete(:active_color) || Style.get(:accent)
      disabled = opts.delete(:disabled) ? true : false
      hover_color = opts.delete(:hover_color) || Style.get(:panel_hi)
      if primary
        color = primary_color
        hover_color = state_tint primary_color, :white, 0.22
        active_color = state_tint primary_color, :dark, 0.2
      end
      shadow = opts.key?(:shadow) ? opts.delete(:shadow) : Style.get(:shadow)
      accent = opts.delete(:accent)
      accent = Style.get(:accent) if accent.nil?
      value = opts.delete(:value)
      sub = opts.delete(:sub)
      align = opts.delete(:align)
      value_color = opts.delete(:value_color)
      sub_color = opts.delete(:sub_color)
      tc_given = opts.key?(:text_color)
      text_color = opts.delete(:text_color)
      atc_given = opts.key?(:active_text_color)
      active_text_color = opts.delete(:active_text_color) || :dark
      role_given = opts.key?(:role)
      role = opts.delete(:role) || :body
      # A two-line button steps its caption down one step, so caption plus
      # subline still fit a normal row. An explicit role: is always honoured.
      role = :small if sub && !role_given
      sub_role = opts.delete(:sub_role)
      radius = widget_radius(opts)
      elevation = opts.key?(:elevation) ? opts.delete(:elevation) : nil

      r = box(opts, w, h)
      x = r[:x]
      y = r[:y]
      key = "btn_#{id}"
      hovered = !disabled && input.pointer_inside?(r)
      focused = store['ui_focus'] == key

      if input.pointer_pressed? && hovered
        store['ui_focus'] = key
        focused = true
      end
      if focused && input.pressed?(:cancel)
        store.delete 'ui_focus'
        focused = false
      end

      clicked = false
      if !disabled && hovered && input.pointer_pressed?
        clicked = true
      end
      if !disabled && focused && input.pressed?(:accept)
        clicked = true
      end
      on_click.call(id) if clicked && on_click

      # Pressed is a held state, not just the click edge: it lasts while the
      # pointer is down on the button (or :accept is held on a focused one).
      held_press = !disabled &&
                   ((hovered && input.pointer_down?) ||
                    (focused && input.held?(:accept)))
      pressed = !disabled && (held_press || clicked)
      motion = advance_motion key, hovered ? 1.0 : 0.0,
                              pressed ? 1.0 : 0.0, focused ? 1.0 : 0.0
      ui_sound motion, hovered, pressed, clicked, sound, disabled
      lift = (motion[:h] * 2.0) - (motion[:p] * 2.0)

      # The button lifts under the pointer. A control that gives no
      # feedback until you press it does not feel like a control, so the
      # hover is part of the default rather than an option.
      bg = if disabled
            Style.get(:panel_d)
          elsif pressed
            active_color
          elsif hovered
            hover_color
          elsif focused
            Style.get(:selection)
          else
            color
          end
      lit = !disabled && (hovered || focused || pressed)

      active_ink = if atc_given
                     active_text_color
                   elsif tc_given
                     text_color
                   else
                     :dark
                   end
      ink = if disabled
              Style.get(:muted)
            elsif pressed
              active_ink
            elsif hovered
              tc_given ? text_color : :white
            else
              tc_given ? text_color : Style.get(:text)
            end
      # A primary button is filled with the accent, so its ink stays dark in
      # every state instead of flipping to white on hover.
      ink = :dark if primary && !disabled && !tc_given
      cap_c = ink
      val_c = disabled ? Style.get(:muted) : (value_color || ink)
      sub_c = if disabled
                Style.get(:muted)
              elsif sub_color
                sub_color
              elsif pressed
                active_ink
              else
                Style.get(:muted)
              end

      sub_c = :dark if primary && !disabled && !sub_color
      border_c = if disabled
                   # Pixel mode has no translucent border: a disabled control
                   # keeps the palette border colour, just unlit.
                   if Console::Pixel.on?
                     Style.get(:border)
                   else
                     Palette.to_hash(Style.get(:border), 130)
                   end
                 elsif lit && accent
                   accent
                 else
                   Style.get(:border)
                 end
      elev = if shadow && !disabled
               elevation.nil? ? :mid : elevation
             end
      # The plate moves with the eased state: hover lifts it, press pushes it
      # down. The hit rect r stays put so the pointer never loses the control.
      plate = { x: r[:x], y: r[:y] + lift, w: r[:w], h: r[:h] }
      # The main action glows. The glow breathes, which costs nothing: the
      # radial texture is cached by shape and the alpha is a sprite tint.
      # The primary button's breathing glow is a soft radial sprite; pixel
      # mode has no falloff, so it is left out rather than drawn as a block.
      if primary && !disabled && !Console::Pixel.on?
        glow_a = (44 + (28 * Math.sin(Kernel.tick_count * 0.095))).to_i
        draw.radial_gradient({ x: plate[:x] - 18, y: plate[:y] - 18,
                               w: plate[:w] + 36, h: plate[:h] + 36,
                               alpha: glow_a },
                             primary_color, nil)
      end
      draw.panel plate.merge(color: bg, border_color: border_c,
                             radius: radius, elevation: elev)
      # Keyboard focus shows a ring that breathes in with the motion value,
      # a second signal alongside the colour change.
      if !disabled && focused && motion[:f] > 0.02
        ring_c = primary ? :white : (accent || Style.get(:accent))
        if Console::Pixel.on?
          # Pixel mode takes no alpha, so the ring is an opaque palette
          # colour and closes in on the plate as focus eases in. The state
          # change still has motion; it just never blends off the palette.
          pad = (4 - (2 * motion[:f])).round
          pad = 2 if pad < 2
          ring = { x: plate[:x] - pad, y: plate[:y] - pad,
                   w: plate[:w] + (pad * 2), h: plate[:h] + (pad * 2) }
          draw.border ring.merge(color: ring_c), 2
        else
          pad = 2
          ring = { x: plate[:x] - pad, y: plate[:y] - pad,
                   w: plate[:w] + (pad * 2), h: plate[:h] + (pad * 2) }
          draw.border ring.merge(color: ring_c,
                                 alpha: (60 + (195 * motion[:f])).to_i), 2
        end
      end
      # An accent bar on the left. It grows in with the hover/focus motion
      # and thickens on press, so a state change is never colour-only.
      if lit && accent && w > 6 && !primary
        my = h >= 12 ? 4 : 2
        bar_t = motion[:h]
        bar_t = motion[:f] if motion[:f] > bar_t
        bar_t = 1.0 if pressed
        mh = (h - (my * 2)) * (0.35 + (0.65 * bar_t))
        mw = 3 + (motion[:p] * 2.0).to_i
        cap_w = w - 8
        mw = cap_w if mw > cap_w
        if mh > 0 && mw > 0
          draw.rect x: x + 3, y: (y + lift + my) + (((h - (my * 2)) - mh) / 2.0),
                    w: mw, h: mh, color: accent
        end
      end

      # The caption, and a second line under it when there is one.
      cap_spec = { role: role }
      # The subline takes the caption's size and weight but not its letter
      # spacing: it is a sentence, not furniture, and tracking would push it
      # out of a short row.
      sub_spec = { role: sub_role || :caption, track: 0 }
      val_w = value.nil? ? 0 : draw.measure_text(value.to_s, cap_spec)[0]
      zone_l = x + 10
      zone_r = x + w - 12 - (value.nil? ? 0 : val_w + 8)
      zone_r = zone_l + 1 if zone_r < zone_l + 1
      a = align || (value.nil? ? :center : :left)
      cap_ax = a == :center ? 0.5 : (a == :right ? 1.0 : 0.0)
      if a == :center
        cap_x = (zone_l + zone_r) / 2.0
      elsif a == :right
        cap_x = zone_r
      else
        cap_x = zone_l
      end
      py = y + lift
      if sub.nil?
        cap_y = py + (h / 2.0)
      else
        cap_m = draw.measure_text(text.to_s, cap_spec)
        sub_m = draw.measure_text(sub.to_s, sub_spec)
        block_h = cap_m[1] + 2 + sub_m[1]
        block_top = py + ((h - block_h) / 2.0) + block_h
        cap_y = block_top - (cap_m[1] / 2.0)
        sub_y = block_top - cap_m[1] - 2 - sub_m[1]
        sub_y = py + 1 if sub_y < py + 1
        cap_y = py + h - 2 if cap_y > py + h - 2
        cap_y = py + 2 if cap_y < py + 2
        draw.text sub.to_s, { x: (a == :center ? cap_x : zone_l),
                              y: sub_y,
                              anchor_x: (a == :center ? 0.5 : 0.0),
                              color: sub_c }.merge(sub_spec)
      end
      draw.text text, x: cap_x, y: cap_y,
                anchor_x: cap_ax, anchor_y: 0.5, color: cap_c,
                role: role

      # A value on the right, for a row that carries a number.
      unless value.nil?
        draw.text value.to_s, x: x + w - 12, y: cap_y,
                  anchor_x: 1.0, anchor_y: 0.5, color: val_c,
                  role: role
      end

      { rect: r, hovered: hovered, focused: focused, clicked: clicked,
        pressed: pressed, disabled: disabled, id: id, text: text,
        hover_t: motion[:h], press_t: motion[:p], focus_t: motion[:f] }
    end

    # A checkbox bound to console UI state. Returns the new value.
    def checkbox(options = {})
      opts = options.dup
      x = opts[:x] || 0
      y = opts[:y] || 0
      key = opts.delete(:key)
      text = opts.delete(:text) || ''
      size = opts.delete(:box) || 22
      role = opts.delete(:role) || :body
      radius = widget_radius(opts, 2)

      r = box(opts, size, size)
      x = r[:x]
      y = r[:y]
      value = store[key] ? true : false
      clicked = input.pointer_inside?(r) && input.pointer_pressed?
      if clicked
        value = !value
        store[key] = value
      end
      hovered = input.pointer_inside?(r)
      border_c = hovered ? Style.get(:accent) : Style.get(:border)
      draw.panel r.merge(color: Style.get(:panel_d), border_color: border_c,
                         radius: radius, elevation: nil)
      if value
        inset = size >= 16 ? 4 : 2
        sq = Geom.inset(r, inset)
        if sq[:w] > 0 && sq[:h] > 0
          draw.rect sq.merge(color: Style.get(:accent))
          if sq[:w] >= 8 && sq[:h] >= 8
            ax = sq[:x] + (sq[:w] * 0.24)
            ay = sq[:y] + (sq[:h] * 0.50)
            bx = sq[:x] + (sq[:w] * 0.42)
            by = sq[:y] + (sq[:h] * 0.26)
            cx = sq[:x] + (sq[:w] * 0.76)
            cy = sq[:y] + (sq[:h] * 0.74)
            draw.line ax, ay, bx, by, :dark, 2
            draw.line bx, by, cx, cy, :dark, 2
          end
        end
      end
      draw.text text, x: x + size + 10, y: y + (size / 2.0), anchor_y: 0.5,
                role: role
      { rect: r, value: value, changed: clicked }
    end

    # A vertical list with keyboard/gamepad navigation.
    #
    #   m = ui.menu x: 640, y: 200, items: ['PLAY', 'OPTIONS'], key: 'main'
    #   goto :play if m[:clicked] == 'PLAY'
    def menu(options = {})
      opts = options.dup
      items = opts.delete(:items) || []
      x = opts[:x] || 0
      y = opts[:y] || 0
      width = opts.delete(:w) || 260
      row_h = opts.delete(:row_h) || Style.get(:row_h)
      gap = opts.delete(:gap) || Style.get(:row_gap)
      key = opts.delete(:key) || 'menu'
      color = opts.delete(:color) || Style.get(:surface)
      active_color = opts.delete(:active_color) || Style.get(:accent)
      on_select = opts.delete(:on_select)
      role = opts.delete(:role) || :body
      radius = widget_radius(opts)
      elevation = opts.key?(:elevation) ? opts.delete(:elevation) : nil

      index = store["menu_index_#{key}"] || opts.delete(:selected) || 0
      index = 0 if index < 0
      index = items.size - 1 if items.size > 0 && index > items.size - 1

      # The box covers every row, so `y:` is its bottom edge and `top:` its top
      # edge, like every other widget. Rows run top-down -- item 0 on top --
      # which is the order :up/:down navigate in.
      count = items.size
      total_h = count > 0 ? (count * (row_h + gap)) - gap : row_h
      anchor = box(opts, width, total_h)
      x = anchor[:x]
      y = anchor[:y]
      top_y = y + total_h

      rects = []
      hovered_index = -1
      items.each_with_index do |item, i|
        cell = { x: x, y: top_y - row_h - (i * (row_h + gap)), w: width, h: row_h }
        rects << cell
        hovered_index = i if input.pointer_inside?(cell)
      end

      clicked = nil
      if hovered_index >= 0
        index = hovered_index
        if input.pointer_pressed?
          clicked = items[index]
        end
      elsif items.size > 0
        # Keyboard / gamepad navigation when the pointer is not on the menu.
        if input.pressed?(:up)
          index -= 1
          index = items.size - 1 if index < 0
        end
        if input.pressed?(:down)
          index += 1
          index = 0 if index > items.size - 1
        end
        if input.pressed?(:accept)
          clicked = items[index]
        end
      end
      store["menu_index_#{key}"] = index
      on_select.call(items[index]) if clicked && on_select

      rects.each_with_index do |cell, i|
        selected = i == index
        cell_border = selected ? active_color : Style.get(:border)
        draw.panel cell.merge(color: (selected ? active_color : color),
                              border_color: cell_border,
                              radius: radius,
                              elevation: (selected ? elevation : nil))
        draw.text items[i].to_s,
                  x: cell[:x] + (cell[:w] / 2.0),
                  y: cell[:y] + (cell[:h] / 2.0),
                  anchor_x: 0.5, anchor_y: 0.5,
                  color: (selected ? :dark : Style.get(:on_surface)),
                  role: role
      end

      { index: index, clicked: clicked, items: rects, labels: items,
        rect: { x: x, y: y, w: width, h: total_h },
        hovered: hovered_index >= 0 }
    end

    # --- typography ------------------------------------------------------

    # Letter-spaced text.
    #
    #   ui.tracked x: 24, y: 700, text: 'STATUS'
    #
    # Tracked caps read as furniture rather than as a list of strings.
    def tracked(options = {})
      opts = options.dup
      str = opts.delete(:text).to_s
      opts[:spacing] ||= 2
      draw.tracked str, opts
    end

    # --- readouts --------------------------------------------------------

    # A labelled number with a bar under it.
    #
    #   ui.stat_row x: 0, y: 0, w: 200, text: 'Strength', value: 50, max: 100
    #
    # A base value is drawn as a ghost segment behind the fill, so a bonus
    # from equipment is visible at a glance.
    def stat_row(options = {})
      opts = options.dup
      x = opts[:x] || 0
      y = opts[:y] || 0
      w = opts.delete(:w) || 100
      caption = opts.delete(:text).to_s
      value = opts.delete(:value) || 0
      max = opts.delete(:max) || 100
      max = 1 if max.to_i < 1
      base = opts.delete(:base) || 0
      color = opts.delete(:color) || Style.get(:accent)
      label_color = opts.delete(:label_color) || Style.get(:text)
      value_color = opts.delete(:value_color) || color
      bar_h = opts.delete(:bar_h) || 6
      size = opts.delete(:size)
      value_size = opts.delete(:value_size)
      role = opts.delete(:role)
      caption_role = opts.delete(:caption_role) || role
      value_role = opts.delete(:value_role) || role

      label_spec = { x: x, y: y, color: label_color }
      label_spec[:size_px] = size if size
      label_spec[:role] = caption_role if caption_role
      draw.text caption, label_spec
      value_spec = { x: x + w, y: y, anchor_x: 1.0, color: value_color }
      value_spec[:size_px] = value_size if value_size
      value_spec[:role] = value_role if value_role
      draw.text value.to_s, value_spec

      bar_y = y - bar_h - 6
      draw.rect x: x, y: bar_y, w: w, h: bar_h, color: Style.get(:panel_d)
      base_w = w * (base.to_f / max.to_f)
      base_w = 0 if base_w < 0
      base_w = w if base_w > w
      draw.rect x: x, y: bar_y, w: base_w, h: bar_h, color: color, alpha: 70 if base_w > 0
      fill = w * (value.to_f / max.to_f)
      fill = 0 if fill < 0
      fill = w if fill > w
      draw.rect x: x, y: bar_y, w: fill, h: bar_h, color: color if fill > 0
      { x: x, y: bar_y, w: w, h: bar_h }
    end


    # A layout container that places children one after another.
    #
    #   ui.stack x: 40, top: 80, w: 320, h: 200,
    #            direction: :vertical, gap: 8, padding: 16 do |s|
    #     s.label  text: 'STATS', role: :heading
    #     s.bar    value: hp, max: max_hp, show_text: 'HP'
    #     s.button text: 'CONTINUE', id: 'continue'
    #   end
    #
    # Vertical stacks run top-down and stretch row widgets (button, checkbox,
    # bar, pips, menu, panel) and labels to the inner width; chips keep their
    # intrinsic width unless `w:` is given. Horizontal stacks run
    # left-to-right and stretch children to the inner height. `padding:`
    # (alias `pad:`) insets the content on every side and
    # `gap:` separates consecutive slots. Omit `h:` to let the stack size
    # itself to its content. Returns { rect:, items:, direction:, gap:,
    # padding: } where items are the child rects in placement order.
    #
    # Inside the block, `slot w:, h:` lays out an arbitrary rect; the
    # convenience methods (label, button, chip, checkbox, bar, pips, menu,
    # tracked, panel) lay out and draw one widget in a single call.
    def stack(options = {})
      opts = options.dup
      s = Stack.new(self, opts)
      yield s if block_given?
      { rect: s.container_rect, items: s.items,
        direction: s.direction, gap: s.gap, padding: s.padding }
    end

    # The cursor for UI#stack. One instance per stack call; it owns the
    # direction, padding, gap and running cursor.
    class Stack
      attr_reader :ui, :items, :direction, :gap, :padding

      def initialize(ui, opts)
        @ui = ui
        @direction = (opts[:direction] || :vertical).to_sym
        @gap = (opts[:gap] || 0).to_f
        @padding = (opts[:padding] || opts[:pad] || 0).to_f
        grid = ui.console.logical_grid
        @x = (opts[:x] || 0).to_f
        @w = (opts[:w] || grid.w).to_f
        @given_h = opts[:h]
        @top_y = if @given_h
                   r = ui.box(opts, @w, @given_h)
                   r[:y] + r[:h]
                 elsif opts[:top]
                   grid.h - opts[:top]
                 elsif opts[:y]
                   opts[:y]
                 else
                   grid.h
                 end
        @top_y = @top_y.to_f
        @inner_x = @x + @padding
        @inner_w = @w - (@padding * 2)
        @inner_h = @given_h ? @given_h.to_f - (@padding * 2) : nil
        @items = []
        if horizontal?
          @cursor = @inner_x
          @max_h = 0.0
        else
          @cursor = @top_y - @padding
          @min_bottom = @cursor
        end
      end

      def horizontal?
        @direction == :horizontal
      end

      def vertical?
        !horizontal?
      end

      # Reserve the next child rect. Vertical stacks default width to the
      # inner width; horizontal stacks default height to the inner height.
      def slot(options = {})
        opts = options || {}
        if horizontal?
          cw = opts[:w].nil? ? @inner_w : opts[:w].to_f
          ch = opts[:h].nil? ? (@inner_h || 0.0) : opts[:h].to_f
          r = { x: @cursor, y: @top_y - @padding - ch, w: cw, h: ch }
          @cursor += cw + @gap
          @max_h = ch if ch > @max_h
        else
          cw = opts[:w].nil? ? @inner_w : opts[:w].to_f
          ch = opts[:h].nil? ? 0.0 : opts[:h].to_f
          r = { x: @inner_x, y: @cursor - ch, w: cw, h: ch }
          @cursor = r[:y] - @gap
          @min_bottom = r[:y] if r[:y] < @min_bottom
        end
        @items << r
        r
      end

      def next_rect(options = {})
        slot(options)
      end

      # Leave `size` pixels of empty space in the flow.
      def spacer(amount = nil)
        size = if amount.is_a?(Hash)
                 (amount[:size] || amount[:h] || amount[:w] || 8).to_f
               elsif amount.nil?
                 8.0
               else
                 amount.to_f
               end
        if horizontal?
          @cursor += size
        else
          @cursor -= size
          @min_bottom = @cursor if @cursor < @min_bottom
        end
        size
      end

      def container_rect
        h = if @given_h
              @given_h.to_f
            elsif horizontal?
              @padding * 2 + @max_h
            elsif @items.empty? && @min_bottom == @top_y - @padding &&
                  @cursor == @top_y - @padding
              @padding * 2
            else
              @top_y - @min_bottom + @padding
            end
        { x: @x, y: @top_y - h, w: @w, h: h }
      end

      def label(options = {})
        opts = options.dup
        h = opts[:h] || @ui.draw.measure_text(opts[:text].to_s, opts)[1]
        w = opts[:w]
        r = slot(w: w, h: h)
        opts.delete :h
        opts.delete :w
        @ui.label opts.merge(x: r[:x], y: r[:y])
      end

      def tracked(options = {})
        opts = options.dup
        h = opts[:h] || @ui.draw.measure_text(opts[:text].to_s, opts)[1]
        w = opts[:w]
        r = slot(w: w, h: h)
        opts.delete :h
        opts.delete :w
        @ui.tracked opts.merge(x: r[:x], y: r[:y])
      end

      def button(options = {})
        opts = options.dup
        h = opts[:h] || @ui.control_height
        w = opts[:w] || @inner_w
        r = slot(w: w, h: h)
        @ui.button opts.merge(x: r[:x], y: r[:y], w: r[:w], h: r[:h])
      end

      def chip(options = {})
        opts = options.dup
        text = opts[:text].to_s
        pad = opts[:pad] || Style.get(:pad)
        tw, th = @ui.draw.measure_text(text, opts)
        w = opts[:w] || (tw + (pad * 2))
        h = opts[:h] || (th + (pad * 2))
        r = slot(w: w, h: h)
        opts.delete :w
        opts.delete :h
        @ui.chip opts.merge(x: r[:x], y: r[:y])
      end

      def checkbox(options = {})
        opts = options.dup
        size = opts[:box] || 22
        h = opts[:h] || size
        w = opts[:w] || @inner_w
        r = slot(w: w, h: h)
        opts.delete :w
        opts.delete :h
        @ui.checkbox opts.merge(x: r[:x], y: r[:y])
      end

      def bar(options = {})
        opts = options.dup
        w = opts[:w] || @inner_w
        h = opts[:h] || 18
        r = slot(w: w, h: h)
        @ui.bar opts.merge(x: r[:x], y: r[:y], w: r[:w], h: r[:h])
      end

      def pips(options = {})
        opts = options.dup
        w = opts[:w] || @inner_w
        h = opts[:h] || 14
        r = slot(w: w, h: h)
        @ui.pips opts.merge(x: r[:x], y: r[:y], w: r[:w], h: r[:h])
      end

      def menu(options = {})
        opts = options.dup
        items = opts[:items] || []
        row_h = opts[:row_h] || Style.get(:row_h)
        gap = opts[:gap] || Style.get(:row_gap)
        count = items.size
        total_h = count > 0 ? (count * (row_h + gap)) - gap : row_h
        w = opts[:w] || @inner_w
        r = slot(w: w, h: total_h)
        opts.delete :h
        @ui.menu opts.merge(x: r[:x], y: r[:y], w: r[:w])
      end

      def panel(options = {})
        opts = options.dup
        w = opts[:w] || @inner_w
        h = opts[:h] || 0
        r = slot(w: w, h: h)
        @ui.panel opts.merge(x: r[:x], y: r[:y], w: r[:w], h: r[:h])
      end
    end

    # --- chrome ----------------------------------------------------------

    # The strip across the top of a screen.
    #
    #   ui.status_bar items: [['Week', '1'], ['Turn', '0']], money: 2500
    #
    # The items are [caption, value] pairs. The money sits on the right.
    def status_bar(options = {})
      opts = options.dup
      items = opts.delete(:items) || []
      money = opts.delete(:money)
      caption_role = opts.delete(:caption_role) || :caption
      role = opts.delete(:role)
      x = opts[:x] || 0
      w = opts.delete(:w) || @console.logical_grid.w
      h = opts.delete(:h) || 44
      r = box(opts, w, h)
      x = r[:x]
      y = r[:y]

      draw.rect x: x, y: y - 3, w: w, h: h, color: :black, alpha: 120
      draw.rect x: x, y: y, w: w, h: h, color: Style.get(:panel)
      draw.line x, y + h, x + w, y + h, Style.get(:border), 1
      seg = 32 < w ? 32 : w
      draw.line x, y + h, x + seg, y + h, Style.get(:accent), 1

      cx = x + 20
      items.each_with_index do |item, i|
        if i > 0
          draw.line cx - 13, y + 12, cx - 13, y + h - 12,
                    Style.get(:border), 1
        end
        caption = item[0].to_s
        value = item[1].to_s
        color = item[2] || Style.get(:text)
        lw = draw.tracked(caption, x: cx, y: y + (h / 2.0), anchor_y: 0.5,
                          color: Style.get(:muted),
                          role: caption_role)[:w]
        mspec = {}
        mspec[:role] = role if role
        vw = draw.measure_text(value, mspec)[0]
        draw.text value, x: cx + lw + 10, y: y + (h / 2.0), anchor_y: 0.5,
                  color: color, role: role
        cx += lw + 10 + vw + 26
      end

      unless money.nil?
        money_text = money.to_s + ' CR'
        mspec = {}
        mspec[:role] = role if role
        mtw, mth = draw.measure_text(money_text, mspec)
        chip_w = mtw + 12
        chip_h = mth + 12
        chip_opts = { x: x + w - 20 - chip_w,
                      y: y + ((h - chip_h) / 2.0),
                      text: money_text, color: Style.get(:accent2) }
        chip_opts[:role] = role if role
        chip chip_opts
      end
      { x: x, y: y, w: w, h: h }
    end

    # A darkening at the edges of the screen, so the interface sits on the
    # picture instead of fighting it.
    def vignette(options = {})
      opts = options.dup
      strength = opts.delete(:strength) || 110
      band = opts.delete(:band) || 60
      steps = opts.delete(:steps) || 6
      grid = @console.logical_grid
      steps.times do |i|
        a = ((strength * (i + 1)) / steps).to_i
        inset = band - ((i * band) / steps)
        draw.rect x: 0, y: 0, w: inset, h: grid.h, color: :black, alpha: a
        draw.rect x: grid.w - inset, y: 0, w: inset, h: grid.h, color: :black, alpha: a
        draw.rect x: 0, y: 0, w: grid.w, h: inset, color: :black, alpha: a
        draw.rect x: 0, y: grid.h - inset, w: grid.w, h: inset, color: :black, alpha: a
      end
      nil
    end

    # A wash over a region that fades out to the right, so type stays
    # legible over a bright background.
    def scrim(options = {})
      opts = options.dup
      x = opts[:x] || 0
      y = opts[:y] || 0
      w = opts.delete(:w) || 200
      h = opts.delete(:h) || 100
      color = opts.delete(:color) || :black
      alpha = opts.delete(:alpha) || 200
      steps = opts.delete(:steps) || 24
      steps.times do |i|
        t = i.to_f / steps
        a = (alpha * (1 - t)).to_i
        draw.rect x: x + (w * t), y: y, w: (w / steps.to_f) + 1, h: h,
                   color: color, alpha: a
      end
      nil
    end

    # --- HUD --------------------------------------------------------------

    # The debug/status overlay. Toggle with :debug_toggle (F1).
    def hud(_options = {})
      return nil unless @console.show_hud
      grid = @console.logical_grid
      lines = []
      lines << "fps #{DR.current_framerate.round}"
      lines << "scene #{@console.scenes.current_name} depth #{@console.scenes.depth}"
      counts = @console.kind_counts
      lines << "entities #{@console.entities.size} " \
               "#{counts.map { |k, v| "#{k}:#{v}" }.join(' ')}".strip
      lines << "tweens #{@console.tweens.tweens.size} " \
               "timers #{@console.tweens.timers.size} " \
               "tickers #{@console.tweens.tickers.size}"

      missing = Sprites.missing_names
      unless missing.size == 0
        lines << "MISSING SPRITES #{missing.size}"
        missing.first(5).each { |m| lines << "  #{m}" }
      end

      pad = 10
      line_h = 14
      header_h = 24
      header = 'CONSOLE / DEBUG'
      max_w = draw.tracked_width(header, -2, nil, nil, 2)
      lines.each do |line|
        lw = draw.measure(line, -3)[0]
        max_w = lw if lw > max_w
      end
      box_w = max_w + (pad * 2)
      cap_w = grid.w - 20
      box_w = cap_w if box_w > cap_w
      box_w = 140 if box_w < 140
      box_h = (pad * 2) + header_h + (lines.size * line_h)
      bx = grid.w - box_w - 10
      by = grid.h - box_h - 10
      r = { x: bx, y: by, w: box_w, h: box_h }
      draw.panel r.merge(color: Style.get(:panel_d))
      draw.tracked header, x: bx + pad, y: by + box_h - pad,
                    anchor_y: 1.0, size_enum: -2, spacing: 2,
                    color: Style.get(:accent)
      sep_y = by + box_h - pad - header_h + 8
      draw.line bx + pad, sep_y, bx + box_w - pad, sep_y,
                Style.get(:border), 1
      lines.each_with_index do |line, i|
        ty = sep_y - 6 - (i * line_h)
        draw.text line, x: bx + pad, y: ty, anchor_y: 1.0,
                  size_enum: -3, color: Style.get(:text)
      end
      { rect: r, lines: lines }
    end

    # A centred modal card for title / pause / game-over screens.
    def card(options = {})
      opts = options.dup
      grid = @console.logical_grid
      w = opts.delete(:w) || 420
      h = opts.delete(:h) || 300
      dim = opts.key?(:dim) ? opts.delete(:dim) : true
      color = opts.delete(:color) || Style.get(:surface)
      alpha = opts.delete(:alpha)
      shadow = opts.key?(:shadow) ? opts.delete(:shadow) : Style.get(:shadow)
      radius = widget_radius(opts)
      elevation = opts.key?(:elevation) ? opts.delete(:elevation)
                                        : (shadow ? :mid : nil)
      elevation = nil if alpha == 0
      if dim
        draw.rect x: 0, y: 0, w: grid.w, h: grid.h, color: :black,
                  alpha: opts.delete(:dim_alpha) || 170
      end
      r = Geom.place(Geom.screen_rect(grid),
                     x: 0.5, y: 0.5, w: w, h: h,
                     anchor_x: 0.5, anchor_y: 0.5)
      draw.panel r.merge(color: color, alpha: alpha,
                         radius: radius, elevation: elevation)
      r
    end
  end
end