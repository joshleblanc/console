# ART: a quiet mountain observatory at dusk -- cold slate blue under one
#      warm amber lamp, calm and clear
#
# Starter template. A new cart made with `./bin/new-cart <name>` copies this
# directory; the two scenes show the console's runtime doing the work:
#
#   - filled, rounded, elevated surfaces from Style tokens
#   - role-based type (no hand-picked pixels)
#   - runtime UI buttons with eased resting/hover/focus/pressed motion
#   - declarative scene transitions (fade in, slide on the way to play)
#   - runtime shockwave rings, sparkles and bursts ordered under the UI
#
# Capture it with:
#
#   ./bin/look starter
TITLE = 'starter'

class Starter
  # Optional: short names for assets. Anything under this cart's own sprites/
  # is already reachable by name without this.
  def self.assets
    {}
  end

  # Called once, when the console boots.
  def setup
    scene :title, TitleScene, transition: :fade, duration: 10
    scene :play, PlayScene, transition: :slide, duration: 12
  end

  # The shared sky for both scenes: a vertical dusk gradient, a warm amber
  # lamp glow, stars, two ridges and the observatory silhouette. Drawn through
  # the same ordered primitives as everything else.
  def self.draw_sky(draw)
    grid = draw.args.grid
    w = grid.w
    h = grid.h
    draw.vgradient({ x: 0, y: 0, w: w, h: h }, :dark, :selection, 20)

    i = 0
    while i < 28
      sx = 600 + ((i * 97) % (w - 640))
      sy = 300 + ((i * 53) % (h - 360))
      r = (i % 3) == 0 ? 1.6 : 1.1
      draw.circle x: sx, y: sy, r: r, color: :text,
                  alpha: 70 + ((i * 37) % 90)
      i += 1
    end

    bx = (w * 0.77)
    by = (h * 0.40)
    pulse = Math.sin(Kernel.tick_count * 0.05) * 2.0
    draw.radial_gradient({ x: bx - 220, y: by - 220, w: 440, h: 440,
                           from: :accent2, alpha: 120 }, :accent2, nil)

    draw.triangle [w * 0.30, 0], [w * 0.76, h * 0.34], [w, 0], :panel
    draw.triangle [w * 0.56, 0], [w * 0.86, h * 0.26], [w + 40, 0], :panel_d
    draw.triangle [0, 0], [w * 0.24, h * 0.22], [w * 0.46, 0], :panel_d

    # Observatory: a dark dome on a short tower with the amber lamp in the
    # middle of the dome, plus a breathing ring so it reads as lit.
    draw.panel x: bx - 28, y: by - 108, w: 56, h: 118,
               color: :panel_d, radius: 6, elevation: nil,
               border_color: :panel_d
    draw.circle x: bx, y: by - 6, r: 40, color: :panel_d
    draw.circle x: bx, y: by - 6, r: 13 + pulse, color: :accent2
    draw.circle x: bx, y: by - 6, r: 24, color: :accent2, alpha: 70
    draw.ring x: bx, y: by - 6, r: 52 + pulse, thickness: 2,
              color: :accent2, alpha: 110
  end

  class TitleScene
    def render
      Starter.draw_sky draw

      ui.panel x: 64, top: 120, w: 560, h: 330,
               color: Style.get(:surface), elevation: :mid

      ui.stack x: 96, top: 152, w: 496, direction: :vertical, gap: 16 do |s|
        s.tracked text: 'MOUNTAIN OBSERVATORY', role: :caption,
                  color: Style.get(:muted)
        s.label text: 'Night Watch', role: :title
        s.label text: 'Keep the amber lamp lit over the ridge.',
                role: :body, color: Style.get(:on_surface)
        s.button text: 'BEGIN WATCH', id: 'begin', h: 52, role: :body,
                 on_click: ->(_) { goto :play }
        s.button text: 'FIELD NOTES', id: 'notes', h: 44, role: :body,
                 on_click: ->(_) { notes_pulse }
      end
    end

    # A small acknowledgement so the secondary button is not a dead end:
    # it rings the beacon without leaving the title screen.
    def notes_pulse
      ring x: 985, y: 281, max_r: 46, life: 20, thickness: 3, color: :accent
      sparkle x: 985, y: 281, size: 30, life: 16, color: :white
    end
  end

  class PlayScene
    def render
      Starter.draw_sky draw

      # Effects sit between the sky and the interface: the card below draws
      # over them, so a burst can never cover the controls.
      draw_particles

      ui.panel x: 64, top: 120, w: 560, h: 356,
               color: Style.get(:surface), elevation: :mid

      ui.stack x: 96, top: 152, w: 496, direction: :vertical, gap: 16 do |s|
        s.tracked text: 'SIGNAL MONITOR', role: :caption,
                  color: Style.get(:muted)
        s.label text: 'Night Watch', role: :title
        s.label text: 'The beacon holds steady over the ridge.',
                role: :body, color: Style.get(:on_surface)
        s.bar value: 82, max: 100, h: 14, color: Style.get(:accent2)
        s.button text: 'PING BEACON', id: 'ping', h: 52, role: :body,
                 on_click: ->(_) { ping_beacon }
        s.button text: 'RETURN TO TITLE', id: 'back', h: 44, role: :body,
                 on_click: ->(_) { goto :title }
      end
    end

    def ping_beacon
      ring x: 985, y: 281, max_r: 60, life: 22, thickness: 4, color: :accent2
      ring x: 985, y: 281, max_r: 92, life: 26, thickness: 3, color: :accent,
           delay: 5
      ring x: 985, y: 281, max_r: 124, life: 30, thickness: 2, color: :accent2,
           delay: 10
      sparkle x: 985, y: 281, size: 46, life: 18, color: :white
      burst x: 985, y: 281, count: 18, color: [:accent2, :white, :accent],
            speed: 3.4, life: 26, gravity: 0.05, size: 4
      sfx :coin
    end
  end
end
