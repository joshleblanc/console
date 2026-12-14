# Console::Tween -- frame-driven interpolation and a tick scheduler.
#
# Tweening removes the "remember the start value, then lerp every frame"
# boilerplate that otherwise shows up in every prototype.
#
#   tween(entity, :x, to: 400, in: 30)                # linear over 30 ticks
#   tween(entity, :alpha, to: 0, in: 30, ease: :out)
#   tween(entity, :y, from: 100, to: 0, in: 60, delay: 20)
#   tween(entity, :w, to: 64, in: 20, on_done: -> { sfx :land })
#
# The scheduler handles deferred work, the other half of prototype ergonomics:
#
#   after(30) { spawn Enemy, x: 100, y: 100 }         # in half a second
#   every(60, immediate: true) { next_wave }
module Console
  class Tween
    # Easing curves take a 0..1 progress and return 0..1.
    EASINGS = {
      linear: ->(p) { p },
      in: ->(p) { p * p },
      out: ->(p) { 1.0 - ((1.0 - p) * (1.0 - p)) },
      in_out: ->(p) { p < 0.5 ? (2.0 * p * p) : (1.0 - (((-2.0 * p) + 2.0) ** 2) / 2.0) },
      smooth: ->(p) { p * p * (3.0 - (2.0 * p)) },
      in_cubic: ->(p) { p * p * p },
      out_cubic: ->(p) { 1.0 - ((1.0 - p) * (1.0 - p) * (1.0 - p)) },
      in_out_cubic: ->(p) { p < 0.5 ? (4.0 * p * p * p) : (1.0 - (((-2.0 * p) + 2.0) ** 3) / 2.0) },
      # Out-back deliberately overshoots past 1 mid-curve; that is the point.
      elastic: ->(p) { elastic_out p },
      bounce: ->(p) { bounce p },
      out_back: ->(p) { back_out p }
    }

    # Penner bounceOut. Each branch offsets the *original* progress exactly
    # once, which is what makes the curve finish at 1.
    def self.bounce(p)
      n = 7.5625
      d = 2.75
      if p < (1.0 / d)
        n * p * p
      elsif p < (2.0 / d)
        q = p - (1.5 / d)
        (n * q * q) + 0.75
      elsif p < (2.5 / d)
        q = p - (2.25 / d)
        (n * q * q) + 0.9375
      else
        q = p - (2.625 / d)
        (n * q * q) + 0.984375
      end
    end

    # Out-back overshoot: the value passes its target, then settles back.
    # s is the overshoot strength (2.2 is a visible but not cartoonish hop).
    def self.back_out(p, s = 2.2)
      q = p - 1.0
      1.0 + (((s + 1.0) * q * q * q) + (s * q * q))
    end

    # Run a named easing curve directly. Handy for cart motion that is not a
    # property tween (an overlay, a camera pull, a custom draw offset).
    def self.ease(name, progress)
      fn = EASINGS[name.to_sym] || EASINGS[:linear]
      fn.call(progress)
    end

    # Penner elasticOut: anchored at 0 and 1, overshooting in between.
    def self.elastic_out(p)
      return 0.0 if p <= 0.0
      return 1.0 if p >= 1.0
      ((2 ** (-10 * p)) * Math.sin((((p * 10) - 0.75) * (2 * Math::PI)) / 3.0)) + 1
    end

    attr_reader :target, :property, :to, :duration, :delay, :on_done, :ease_name
    attr_reader :cycle

    def initialize(target, property, options)
      @target = target
      @property = property.to_sym
      @to = options[:to]
      @duration = (options[:in] || 30).to_i
      @duration = 1 if @duration < 1
      @delay = (options[:delay] || 0).to_i
      @ease_name = (options[:ease] || :linear).to_sym
      @ease = EASINGS[@ease_name] || EASINGS[:linear]
      @on_done = options[:on_done]
      @loops = options[:loops] || 1
      @yoyo = options[:yoyo] ? true : false
      @cycle = 0
      # A tween owned by a TweenHost runs on the host's clock; a standalone
      # one runs on the engine's.
      @host = options[:host]
      @started_at = options[:now] || current_tick
      @done = false
      @from = options.key?(:from) ? options[:from] : nil
      @origin = @from
      @reverse = false
    end

    def current_tick
      @host ? @host.tick_count : Kernel.tick_count
    end

    # Lock in the value we are tweening away from.
    def capture!
      @origin = @from.nil? ? @target[@property] : @from
      self
    end

    # The value this pass starts from.
    def from_value
      @reverse ? @to : @origin
    end

    def to_value
      @reverse ? @origin : @to
    end

    def done?
      @done
    end

    def progress(now = current_tick)
      elapsed = now - @started_at - @delay
      return 0.0 if elapsed < 0
      p = elapsed.to_f / @duration
      p > 1.0 ? 1.0 : p
    end

    # Advance to `now` (defaults to the current tick). Returns true while the
    # tween is still running. Passing an explicit tick makes tweens testable
    # without sleeping through real frames.
    def update(now = current_tick)
      return false if @done
      return true if (now - @started_at) < @delay

      p = progress(now)
      t = @ease.call p
      a = from_value
      b = to_value
      apply a, b, t, p

      return true if p < 1.0

      # Finished one pass. Either loop again or finish.
      if @cycle + 1 < @loops
        @cycle += 1
        if @yoyo
          # Reverse direction, keeping the same endpoints, so an even number of
          # yoyo cycles lands back where it started.
          @reverse = !@reverse
        end
        # Without yoyo, every pass replays origin -> to. (Restarting from the
        # value the last pass ended on would make every later pass a no-op,
        # since `to` is absolute.)
        @started_at = now
        return true
      end

      apply a, b, 1.0, 1.0
      @done = true
      @on_done.call @target if @on_done
      false
    end

    private

    def apply(a, b, t, p)
      if a.is_a?(Numeric) && b.is_a?(Numeric)
        @target[@property] = a + ((b - a) * t)
      elsif b.nil?
        @target.delete @property
      elsif p >= 1.0
        @target[@property] = b
      else
        @target[@property] = a
      end
    end
  end

  # The console's tween list plus its tick scheduler.
  #
  # Everything here runs on the host's own clock, which advances once per
  # `update`. Console#tick skips `update` while a pausing push_scene overlay is up, so
  # a pause really is a pause: an `after 300` set just before it still has its
  # remaining time afterwards, instead of firing the moment play resumes.
  class TweenHost
    attr_reader :tweens, :timers, :tickers

    def initialize
      @tweens = []
      @timers = []
      @tickers = []
      @clock = Kernel.tick_count
    end

    def tick_count
      @clock
    end

    # --- tweening ---------------------------------------------------------

    # Tween one property of a Hash-like target. Returns the Tween so callers
    # can cancel or inspect it.
    def tween(target, property, options = {})
      spec = options.merge(host: self)
      spec[:now] = @clock unless options.key?(:now)
      t = Tween.new target, property, spec
      t.capture!
      @tweens << t
      t
    end

    # Tween several properties of one target with identical timing. `from:`
    # and `to:` may be arrays holding one value per property:
    #
    #   tween_all entity, %i[x y], from: [0, 0], to: [100, 50], in: 60
    def tween_all(target, properties, options = {})
      i = -1
      properties.map do |prop|
        i += 1
        spec = {}
        options.each { |k, v| spec[k] = v }
        spec[:from] = options[:from][i] if options[:from].is_a?(Array)
        spec[:to] = options[:to][i] if options[:to].is_a?(Array)
        tween target, prop, spec
      end
    end

    # Tween the same property on each target, each one starting `stagger:`
    # (default 4) ticks after the one before:
    #
    #   stagger cards, :x, from: 0, to: 400, in: 20, stagger: 6
    #
    # `delay:` offsets the whole sequence. Passing an array of properties
    # tweens each target's properties together with tween_all.
    def stagger(targets, property, options = {})
      list = targets.is_a?(Array) ? targets : [targets]
      step = options.key?(:stagger) ? options[:stagger] : (options[:step] || 4)
      step = step.to_i
      base = options[:delay] || 0
      spec_base = {}
      options.each do |k, v|
        next if k == :stagger || k == :step || k == :delay
        spec_base[k] = v
      end
      list.each_with_index.map do |target, i|
        spec = {}
        spec_base.each { |k, v| spec[k] = v }
        spec[:delay] = base.to_i + (i * step)
        if property.is_a?(Array)
          tween_all target, property, spec
        else
          tween target, property, spec
        end
      end
    end

    def cancel_tweens(target, property = nil)
      @tweens.reject! do |t|
        next false unless t.target.equal?(target)
        property.nil? || t.property == property.to_sym
      end
    end

    def cancel_tween(tween)
      @tweens.delete tween
    end

    def tweening?(target)
      @tweens.any? { |t| t.target.equal?(target) }
    end

    # --- scheduling -------------------------------------------------------

    # Run a block once, `ticks` frames from now. Returns a handle you can pass
    # to cancel_timer.
    def after(ticks, &block)
      entry = { at: tick_count + ticks.to_i, block: block }
      @timers << entry
      entry
    end

    # Run a block on a fixed cadence. `immediate: true` also runs it now.
    def every(ticks, options = {}, &block)
      period = ticks.to_i
      period = 1 if period < 1
      entry = { period: period,
                next_at: tick_count + (options[:immediate] ? 0 : period),
                block: block }
      @tickers << entry
      entry
    end

    # Run a block once, on the next frame.
    def next_tick(&block)
      after 0, &block
    end

    def cancel_timer(entry)
      @timers.delete entry
    end

    def cancel_ticker(entry)
      @tickers.delete entry
    end

    def pending_timers
      @timers.size
    end

    # --- frame ------------------------------------------------------------

    # Advance everything. Timers fire before tickers, which fire before
    # tweens, so a timer that starts a tween behaves predictably.
    def update
      @clock += 1
      now = @clock

      due = @timers.select { |t| t[:at] <= now }
      @timers = @timers - due
      due.each { |t| t[:block].call }

      firing = @tickers.select { |t| t[:next_at] <= now }
      firing.each do |t|
        t[:next_at] = now + t[:period]
        t[:block].call
      end

      @tweens.dup.each { |t| t.update now }
      @tweens.reject! { |t| t.done? }
    end

    def clear
      @tweens = []
      @timers = []
      @tickers = []
    end
  end
end