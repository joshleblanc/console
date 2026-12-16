# Console::Particles -- fire-and-forget particle bursts.
#
#   burst x: 100, y: 200                          # a shower of sparks
#   burst x: 100, y: 200, shake: 6                # ...plus camera.shake 6
#   burst :explosion, x: 100, y: 200              # a preset (shakes too)
#   burst :smoke, x: 100, y: 200, color: :gray    # a preset, overridden
#
#   camera.apply do
#     draw_particles                              # world space, like entities
#   end
#
# Particles are plain hashes stepped by the console in the same frame slot as
# tweens, so they freeze under a pausing overlay. They are never drawn on
# their own: call `draw_particles` where they belong in the layering.
module Console
  class Particles
    DEFAULTS = { count: 24, color: :warn, speed: 4.0, life: 30, size: 3,
                 gravity: 0.15, drag: 0.96, angle: 90, spread: 360,
                 grow: 0, alpha: 255 }

    # Overrides of DEFAULTS. A cart may add its own:
    #   Console::Particles::PRESETS[:confetti] = { color: %i[good bad accent] }
    PRESETS = {
      sparks: {},
      explosion: { count: 40, color: %i[warn accent2 bad], speed: 6.0,
                   life: 36, size: 5, gravity: 0.05, drag: 0.92,
                   shake: [8, 14] },
      smoke: { count: 12, color: :muted, speed: 1.0, life: 60, size: 6,
               grow: 0.3, gravity: -0.03, drag: 0.98, spread: 60, alpha: 160 },
      dust: { count: 10, color: :muted, speed: 2.0, life: 20, size: 2,
              gravity: 0.1, spread: 160 }
    }

    attr_reader :list, :rings, :sparkles

    def initialize
      @list = []
      @rings = []
      @sparkles = []
    end

    # Emit `count` particles at x/y. `angle` (degrees, 90 is up) and `spread`
    # aim the burst; speed and life vary by up to half so it never looks
    # stamped. `color:` may be a list, picked per particle. `shake:` is a
    # camera.shake magnitude, or [magnitude, ticks].
    def burst(preset = nil, options = {})
      # mruby binds `burst x: 1` to the first optional param.
      if preset.is_a?(Hash)
        options = preset
        preset = nil
      end
      base = PRESETS[preset || :sparks]
      unless base
        Console.warn "particle preset not found: #{preset} (using sparks)"
        base = {}
      end
      o = DEFAULTS.merge(base).merge(options)
      colors = o[:color]
      colors = [colors] unless colors.is_a?(Array) && !colors[0].is_a?(Numeric)
      o[:count].to_i.times do
        a = (o[:angle] + ((rand - 0.5) * o[:spread])) * Math::PI / 180.0
        s = o[:speed] * (0.5 + (rand * 0.5))
        life = (o[:life] * (0.5 + (rand * 0.5))).to_i + 1
        @list << { x: o[:x] || 0, y: o[:y] || 0,
                   vx: Math.cos(a) * s, vy: Math.sin(a) * s,
                   life: life, max: life, size: o[:size],
                   color: colors[(rand * colors.size).to_i],
                   gravity: o[:gravity], drag: o[:drag], grow: o[:grow],
                   alpha: o[:alpha] }
      end
      shake = o[:shake]
      Console.camera.shake(*(shake.is_a?(Array) ? shake : [shake])) if shake && Console.camera
      self
    end

    # A shockwave ring expanding from r to max_r, fading out. `delay:`
    # holds it back so several rings can be staggered without timers.
    #
    #   ring x: 100, y: 100, max_r: 70, life: 24, color: :accent
    #   ring x: 100, y: 100, max_r: 90, life: 30, delay: 6, ease: :out_cubic
    def ring(options = {})
      o = { x: 0, y: 0, r: 0, max_r: 80, life: 24, thickness: 3,
            color: :white, alpha: 220, delay: 0, ease: :out_cubic }.merge(options)
      life = o[:life].to_i
      life = 1 if life < 1
      @rings << { x: o[:x], y: o[:y], r: o[:r].to_f, max_r: o[:max_r].to_f,
                  life: life, max: life, thickness: o[:thickness].to_f,
                  color: o[:color], alpha: o[:alpha].to_i,
                  delay: o[:delay].to_i, ease: o[:ease] }
      self
    end

    # A bright point that flashes: an expanding ring plus a fading core.
    def sparkle(options = {})
      o = { x: 0, y: 0, size: 28, life: 18, thickness: 2,
            color: :white, alpha: 255, delay: 0, ease: :out_cubic }.merge(options)
      life = o[:life].to_i
      life = 1 if life < 1
      @sparkles << { x: o[:x], y: o[:y], size: o[:size].to_f,
                     life: life, max: life, thickness: o[:thickness].to_f,
                     color: o[:color], alpha: o[:alpha].to_i,
                     delay: o[:delay].to_i, ease: o[:ease] }
      self
    end

    def update
      @list.each do |p|
        p[:vx] *= p[:drag]
        p[:vy] = (p[:vy] * p[:drag]) - p[:gravity]
        p[:x] += p[:vx]
        p[:y] += p[:vy]
        p[:size] += p[:grow]
        p[:life] -= 1
      end
      @list.reject! { |p| p[:life] <= 0 }

      @rings.each do |r|
        if r[:delay] > 0
          r[:delay] -= 1
        else
          r[:life] -= 1
        end
      end
      @rings.reject! { |r| r[:life] <= 0 }

      @sparkles.each do |s|
        if s[:delay] > 0
          s[:delay] -= 1
        else
          s[:life] -= 1
        end
      end
      @sparkles.reject! { |s| s[:life] <= 0 }
    end

    # Effects draw in the order they belong in the stack: shockwave rings
    # beneath, sparkles above them, then the particles on top. Everything
    # goes through Console::Draw's ordered primitives, so calling this before
    # a HUD keeps the HUD above the effects.
    def draw(draw)
      @rings.each do |r|
        next if r[:delay] > 0
        p = 1.0 - (r[:life].to_f / r[:max])
        e = Tween.ease(r[:ease], p)
        rad = r[:r] + ((r[:max_r] - r[:r]) * e)
        next if rad <= 0
        a = (r[:alpha] * (1.0 - p)).to_i
        draw.ring x: r[:x], y: r[:y], r: rad, thickness: r[:thickness],
                  color: r[:color], alpha: a
      end
      @sparkles.each do |s|
        next if s[:delay] > 0
        p = 1.0 - (s[:life].to_f / s[:max])
        e = Tween.ease(s[:ease], p)
        a = (s[:alpha] * (1.0 - p)).to_i
        rad = s[:size] * e
        if rad > 0
          draw.ring x: s[:x], y: s[:y], r: rad, thickness: s[:thickness],
                    color: s[:color], alpha: a
        end
        core = s[:size] * 0.28 * (1.0 - p)
        if core > 0
          draw.circle x: s[:x], y: s[:y], r: core, color: s[:color], alpha: a
        end
      end
      @list.each do |p|
        s = p[:size]
        # Round, not square: a burst of axis-aligned rectangles reads as a
        # debug overlay. The disc texture is cached by size, so a particle is
        # still one sprite however many are on screen.
        draw.circle x: p[:x], y: p[:y], r: (s / 2.0),
                    color: p[:color],
                    alpha: (p[:alpha] * p[:life] / p[:max]).to_i
      end
    end

    def count
      @list.size
    end

    def effect_count
      @list.size + @rings.size + @sparkles.size
    end

    def clear
      @list = []
      @rings = []
      @sparkles = []
    end
  end
end
