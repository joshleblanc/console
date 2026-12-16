# Console::Audio -- sound effects and music.
#
# DragonRuby has no `play` method: you write into `args.audio` keyed by a symbol
# of your choosing. This module wraps that so a cart says `sfx(:jump)` and never
# touches a file path. Every named sfx owns one stable channel, so asking for a
# sound that is already playing replaces it instead of stacking another copy.
#
#   sfx :jump
#   sfx :hit, pitch: 0.8, gain: 0.6
#   synth :coin                    # no file needed; see Console::Synth
#   music :title
#   music :level, gain: 0.6, crossfade: 0.8
#   duck 0.35, duration: 1.2
#   music_gain 0.4
#   stop_music
#
# Music is tracked under one stable key, so calling `music` again swaps the
# track instead of stacking loops. A switch with `crossfade:` seconds keeps the
# old track on a second channel while one fades out and the new one fades in.
# `duck` lowers the current track temporarily (a level-complete sting, a voice
# line) and restores it without touching the track's own gain.
module Console
  class Audio
    SFX_KEY_PREFIX = 'sfx_'
    MUSIC_KEY = 'console_music'
    MUSIC_FADE_KEY = 'console_music_fade'
    # Minimum gap between two plays of the same sound, in seconds. A single
    # click that fires a sound from both a press and a hover handler, or a
    # burst of collisions in one frame, would otherwise stack ten copies into
    # one distorted sample.
    SFX_GAP = 0.07
    # Duck envelope shape, in seconds. Both are clamped to half the duck's
    # duration when a shorter duck is requested.
    DUCK_ATTACK = 0.12
    DUCK_RELEASE = 0.30
    FRAME_DT = 1.0 / 60.0

    attr_reader :registry
    attr_accessor :master_gain, :sfx_gap

    def initialize(args)
      @args = args
      @registry = {}
      @master_gain = 1.0
      @sfx_gap = SFX_GAP
      @last_sfx = {}
      @sfx_channels = {}
      @current_music = nil
      @current_music_name = nil
      @track_gain = 1.0
      @fade_in = nil
      @fade_out = nil
      @duck = nil
      @muted = false
      @missing = []
      @tunes = {}
      @tune_cache = {}
      # The audio module's own clock, in seconds, advanced by update. A tune
      # with a loop point plays its intro once and swaps to the loop when the
      # clock reaches the end of it.
      @clock = 0.0
      @pending_loop = nil
    end

    def args
      @args
    end

    # --- registration -----------------------------------------------------

    # teach the console where a sound lives
    #
    # The path is resolved against the booted cart, so `register :jump,
    # 'sounds/jump.wav'` inside a cart means that cart's own file.
    def register(name, path)
      @registry[name.to_s] = Assets.resolve path
    end

    def register_all(hash)
      hash.each { |k, v| register k, v }
    end

    def music_library(hash)
      hash.each { |k, v| register "music_#{k}", v }
    end

    # Register a tune written as data (see Console::Tune). Nothing is rendered
    # here: the first `music` call renders it, or `render_tune` does it ahead
    # of time.
    #
    #   tune :overworld, bpm: 132, lead: 'e5:2 g5:2', bass: 'c3:4', drums: 'k:4'
    def tune(name, spec = {})
      @tunes ||= {}
      @tunes[name.to_s] = spec
      name
    end

    def tune?(name)
      return false if @tunes.nil?
      @tunes.key? name.to_s
    end

    def tunes
      @tunes.nil? ? [] : @tunes.keys
    end

    # Render (and cache) a tune. Returns the render hash from Console::Tune,
    # or nil when no tune of that name is registered.
    def render_tune(name)
      spec = @tunes.nil? ? nil : @tunes[name.to_s]
      return nil if spec.nil?
      @tune_cache ||= {}
      @tune_cache[name.to_s] ||= Console::Tune.render(spec)
    end

    def tune_rendered?(name)
      return false if @tune_cache.nil?
      @tune_cache.key? name.to_s
    end

    def resolve(name)
      known(name) || begin
        key = name.to_s
        @missing << key unless @missing.include?(key)
        nil
      end
    end

    def known(name)
      key = name.to_s
      @registry[key] || @registry["music_#{key}"] || @registry["sfx_#{key}"]
    end

    def missing_names
      @missing.dup
    end

    # --- sfx --------------------------------------------------------------

    # Play a one-shot. gain and pitch are floats (DragonRuby warns otherwise).
    # The master gain (set by music_gain) scales every sfx, given a gain or not.
    # A name with no registered file but a Synth preset plays the preset.
    def sfx(name, options = {})
      return nil if @muted
      key = name.to_s
      gap = options.key?(:gap) ? options[:gap].to_f
                                : (@sfx_gap.nil? ? SFX_GAP : @sfx_gap.to_f)
      if !known(name) && Synth::PRESETS[name.to_sym]
        return nil unless sfx_allowed?(key, gap)
        @last_sfx[key] = sfx_now
        synth_opts = options.dup
        synth_opts.delete :gap
        entry = synth_entry(name, synth_opts)
        return nil unless entry
        return play_sfx_entry(key, entry)
      end
      path = resolve name
      return nil unless path
      return nil unless sfx_allowed?(key, gap)
      @last_sfx[key] = sfx_now
      entry = { input: path,
                path: path,
                gain: (options[:gain] || 1.0).to_f * @master_gain }
      pitch = options[:pitch]
      entry[:pitch] = pitch.to_f if pitch
      play_sfx_entry(key, entry)
    end

    # Play a synthesized one-shot: a Console::Synth preset and/or synth
    # options, plus gain:/pitch: like sfx. Returns the args.audio entry.
    def synth(preset = nil, options = {})
      # mruby binds `synth freq: 440` to the first optional param.
      if preset.is_a?(Hash)
        options = preset
        preset = nil
      end
      return nil if @muted
      entry = synth_entry(preset, options)
      return nil unless entry
      # Finished one-shots leave args.audio on their own; rotating keys lets
      # direct synth calls overlap without growing the hash.
      @synth_n = ((@synth_n || 0) + 1) % 16
      @args.audio["console_synth_#{@synth_n}"] = entry
      entry
    end

    # --- music ------------------------------------------------------------

    # Start (or swap) the looping music track. Repeating the same name is a
    # no-op, so this is safe to call every frame. With crossfade: seconds the
    # old track fades out while the new one fades in (also a fade-in on the
    # first track); without it the swap is immediate.
    def music(name, options = {})
      return nil if @muted
      current = @current_music_name
      return current if !current.nil? && name.to_s == current.to_s
      # A registered file wins; a tune of that name is the fallback, so a
      # cart can ship a real track over a data one without renaming.
      input = known(name) ? resolve(name) : nil
      intro = nil
      if input.nil? && tune?(name)
        rendered = render_tune(name)
        if rendered
          input = [1, rendered[:rate], rendered[:loop]]
          if rendered[:intro] && rendered[:intro].size > 0
            intro = { input: [1, rendered[:rate], rendered[:intro]],
                      seconds: rendered[:intro].size.to_f / rendered[:rate] }
          end
        end
      end
      unless input
        resolve(name)
        stop_music
        @current_music_name = name
        return nil
      end
      xfade = options.key?(:crossfade) ? options[:crossfade].to_f : 0.0
      old = @current_music
      # A second switch during a transition drops the earlier outgoing track.
      finish_fade_out
      if xfade > 0.0 && old
        old_gain = old[:gain].to_f
        @args.audio.delete MUSIC_KEY
        # DragonRuby mutates a queued entry (it adds :cptr) and ignores any
        # later assignment of that same Hash to args.audio, so the outgoing
        # track needs a fresh entry. playtime keeps it playing where it was.
        fade_entry = {
          input: old[:input],
          looping: true,
          gain: old_gain,
          pitch: (old[:pitch] || 1.0).to_f,
          playtime: (old[:playtime] || 0.0).to_f
        }
        @args.audio[MUSIC_FADE_KEY] = fade_entry
        @fade_out = { entry: fade_entry, from: old_gain, t: 0.0, duration: xfade }
      else
        @args.audio.delete MUSIC_KEY
      end
      @track_gain = (options[:gain] || 1.0).to_f
      @fade_in = xfade > 0.0 ? { t: 0.0, duration: xfade } : nil
      pitch = (options[:pitch] || 1.0).to_f
      @pending_loop = nil
      if intro
        # The intro plays once on the music channel; update swaps in the
        # looping body when the clock reaches the end of it.
        @pending_loop = { input: input, at: @clock + (intro[:seconds] / pitch),
                          pitch: pitch }
        entry = { input: intro[:input], looping: false, gain: 0.0, pitch: pitch }
      else
        entry = { input: input, looping: true, gain: 0.0, pitch: pitch }
      end
      @current_music = entry
      @current_music_name = name
      @args.audio[MUSIC_KEY] = entry
      apply_track_gain
      entry
    end

    # True while a tune's intro is playing and its loop has not started yet.
    def pending_loop?
      !@pending_loop.nil?
    end

    def stop_music
      @args.audio.delete MUSIC_KEY
      @args.audio.delete MUSIC_FADE_KEY
      @pending_loop = nil
      @current_music = nil
      @current_music_name = nil
      @fade_in = nil
      @fade_out = nil
      @duck = nil
      nil
    end

    def music_name
      @current_music_name
    end

    def music_playing?
      !@current_music_name.nil?
    end

    # Temporarily lower the current music track. factor is 1.0 (unchanged) to
    # 0.0 (silent); duration is the total time in seconds before it is back at
    # full volume. The ramp is smoothed by update on the console's clock.
    def duck(factor = 0.35, options = {})
      if factor.is_a?(Hash)
        options = factor
        factor = options.key?(:factor) ? options[:factor] : 0.35
      end
      return nil unless @current_music
      factor = factor.to_f
      factor = 0.0 if factor < 0.0
      factor = 1.0 if factor > 1.0
      duration = options.key?(:duration) ? options[:duration].to_f : 1.0
      return nil if duration <= 0.0
      @duck = { factor: factor, duration: duration, t: 0.0 }
      apply_track_gain
      @duck
    end

    def unduck
      @duck = nil
      apply_track_gain
      nil
    end

    def ducking?
      !@duck.nil?
    end

    # Advance crossfades and the duck envelope. Called once per frame by
    # Console.tick; tests may call it directly with any dt.
    def update(dt = FRAME_DT)
      dt = dt.to_f
      return nil if dt <= 0.0
      @clock += dt
      install_pending_loop if @pending_loop && @clock >= @pending_loop[:at]
      if @fade_out
        f = @fade_out
        f[:t] = f[:t] + dt
        p = f[:duration] > 0.0 ? (f[:t] / f[:duration]) : 1.0
        p = 1.0 if p > 1.0
        g = f[:from] * Math.cos(p * Math::PI * 0.5)
        f[:entry][:gain] = g
        live = @args.audio[MUSIC_FADE_KEY]
        live[:gain] = g if live && !live.equal?(f[:entry])
        finish_fade_out if p >= 0.999999
      end
      if @fade_in
        @fade_in[:t] = @fade_in[:t] + dt
        p = @fade_in[:duration] > 0.0 ? (@fade_in[:t] / @fade_in[:duration]) : 1.0
        @fade_in = nil if p >= 0.999999
      end
      if @duck
        @duck[:t] = @duck[:t] + dt
        @duck = nil if @duck[:t] >= @duck[:duration] - 0.000001
      end
      apply_track_gain
      nil
    end

    # Master volume, 0.0..1.0. Scales the playing track in place (it keeps
    # playing from where it was) and every later sfx and track.
    def music_gain(value)
      if value.nil?
        return @current_music ? @current_music[:gain] : nil
      end
      @master_gain = value.to_f
      apply_track_gain
      @master_gain
    end

    # Volume of the currently playing track only, before the master gain.
    def track_gain(value)
      return nil unless @current_music
      return @track_gain if value.nil?
      @track_gain = value.to_f
      apply_track_gain
      @track_gain
    end

    # --- rate guard -------------------------------------------------------

    # Seconds on the engine clock. The sfx gap is compared against this, so
    # two calls in the same frame are always suppressed unless gap: 0.
    def sfx_now
      Kernel.tick_count / 60.0
    end

    def sfx_allowed?(key, gap)
      return true if gap <= 0.0
      last = @last_sfx[key]
      return true if last.nil?
      (sfx_now - last) >= gap
    end

    # Forget the last play time of one sound (or every sound), so it can
    # sound again immediately. Handy in tests and after a hard scene reset.
    def reset_sfx_gap(name = nil)
      if name.nil?
        @last_sfx = {}
      else
        @last_sfx.delete name.to_s
      end
      nil
    end

    # --- global -----------------------------------------------------------

    def mute
      @muted = true
      stop_music
      @args.audio.volume = 0.0
      true
    end

    def unmute
      @muted = false
      @args.audio.volume = 1.0
      true
    end

    def muted?
      @muted
    end

    def toggle_mute
      @muted ? unmute : mute
    end

    # Stop everything this console owns, leaving other audio alone.
    def stop_all
      stop_music
      @pending_loop = nil
      @sfx_channels.each { |channel, _| @args.audio.delete channel }
      @sfx_channels = {}
      nil
    end

    private

    # Swap the tune's intro for its looping body. A fresh Hash is required:
    # the engine ignores a later assignment of the same one.
    def install_pending_loop
      pending = @pending_loop
      @pending_loop = nil
      return nil if pending.nil?
      entry = { input: pending[:input], looping: true, gain: 0.0,
                pitch: pending[:pitch] }
      @current_music = entry
      @args.audio[MUSIC_KEY] = entry
      apply_track_gain
      entry
    end

    # Remove the outgoing crossfade track and forget the transition.
    def finish_fade_out
      @fade_out = nil
      @args.audio.delete MUSIC_FADE_KEY
      nil
    end

    # Give a one-shot its own stable, name-derived channel. Assigning a fresh
    # Hash to a live key stops the copy already there and starts the new one,
    # so re-requesting a sound replaces it instead of stacking a second copy.
    # The engine mutates queued entries (adding :cptr), so each play needs a
    # new Hash.
    def play_sfx_entry(key, entry)
      channel = SFX_KEY_PREFIX + key
      @args.audio[channel] = entry
      @sfx_channels[channel] = true
      entry
    end

    # Build the args.audio entry for a synthesized preset/options hash.
    def synth_entry(preset, options)
      base = preset ? Synth::PRESETS[preset.to_sym] : {}
      unless base
        Console.warn "synth preset not found: #{preset}"
        return nil
      end
      shape = base.merge options
      shape.delete :gain
      shape.delete :pitch
      { input: [1, Synth::RATE, Synth.samples(shape)],
        gain: (options[:gain] || 1.0).to_f * @master_gain,
        pitch: (options[:pitch] || 1.0).to_f }
    end

    # Shape of the duck envelope at the current time: 1.0 outside a duck,
    # down to factor across the hold, smoothly back up over the release.
    def duck_scale
      return 1.0 unless @duck
      d = @duck
      dur = d[:duration]
      return 1.0 if dur <= 0.0
      factor = d[:factor]
      t = d[:t]
      half = dur * 0.5
      attack = DUCK_ATTACK < half ? DUCK_ATTACK : half
      release = DUCK_RELEASE < half ? DUCK_RELEASE : half
      if t < attack
        1.0 - ((1.0 - factor) * (t / attack))
      elsif t > (dur - release)
        p = (t - (dur - release)) / release
        p = 1.0 if p > 1.0
        factor + ((1.0 - factor) * p)
      else
        factor
      end
    end

    # DragonRuby reads args.audio entries every frame, so changing :gain on the
    # live entry adjusts the volume without restarting the track.
    def apply_track_gain
      return unless @current_music
      fade = 1.0
      if @fade_in
        p = @fade_in[:duration] > 0.0 ? (@fade_in[:t] / @fade_in[:duration]) : 1.0
        p = 1.0 if p > 1.0
        fade = Math.sin(p * Math::PI * 0.5)
      end
      gain = (@track_gain || 1.0) * @master_gain * duck_scale * fade
      @current_music[:gain] = gain
      live = @args.audio[MUSIC_KEY]
      live[:gain] = gain if live && !live.equal?(@current_music)
      gain
    end
  end
end
