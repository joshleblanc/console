# Console::Tune -- chiptune music written as data, rendered to samples.
#
# No audio file and no audio model: a tune is a tempo plus a few voices,
# each a string of notes, and the console renders it once into a mono sample
# array the existing music path plays (looping, crossfade and duck all work
# exactly as they do for a file).
#
#   tune :overworld,
#        bpm: 132,
#        lead:  'e5:2 g5:2 e5:2 c5:2 d5:2 e5:2 g5:4',
#        bass:  'c3:4 .:4 g2:4 .:4',
#        drums: 'k:4 h:2 s:4 h:2'
#
#   music :overworld, crossfade: 0.8
#
# A note is a name and an octave (c4, f#3, bb2) or a frequency in Hz, and an
# optional length in STEPS: one step is a sixteenth note, so :4 is a quarter
# and :16 is a whole bar. A rest is r, . or -.
#
# Voices: lead (square), arp/harmony (thin square), bass (triangle) and
# drums (k kick, s snare, h hat, o open hat, x hat). A voice is either the
# pattern on its own or a hash that tunes it:
#
#   tune :boss,
#        bpm: 150,
#        lead: { pattern: 'a4:2 .:2 a4:2 .:2', wave: :saw, gain: 0.2 },
#        drums: 'k:2 s:2 k:2 s:2'
#
# loop: <step> splits the tune: everything before it plays ONCE, everything
# from it on repeats forever. Without it the whole tune repeats.
#
# Rendering is a per-sample Ruby loop, so a tune is rendered ONCE -- at first
# play, or ahead of time with render_tune -- and cached. A long tune costs a
# noticeable moment the first time it is asked for.
module Console
  module Tune
    extend self

    RATE = 22050
    STEPS_PER_BEAT = 4

    NOTE_BASE = { 'c' => 0, 'd' => 2, 'e' => 4, 'f' => 5,
                  'g' => 7, 'a' => 9, 'b' => 11 }

    RESTS = %w[r . - _ rest]

    # Per-voice defaults. A voice hash overrides any of these.
    VOICES = {
      lead:    { wave: :square, duty: 0.5, gain: 0.30 },
      arp:     { wave: :square, duty: 0.25, gain: 0.16 },
      harmony: { wave: :square, duty: 0.25, gain: 0.16 },
      bass:    { wave: :triangle, duty: 0.5, gain: 0.38 },
      drums:   { wave: :noise, duty: 0.5, gain: 0.34 }
    }

    WAVE_IDS = { square: 0, triangle: 1, saw: 2, sine: 3, noise: 4 }

    # --- notes -----------------------------------------------------------

    # The frequency of a note token, or nil when it is not a note.
    #   note_freq 'a4'  => 440.0
    #   note_freq 'c#4' => 277.18
    #   note_freq 'bb2' => 116.54
    #   note_freq '220' => 220.0
    def note_freq(token)
      t = token.to_s.downcase
      return nil if t.empty?
      return t.to_f if all_digits?(t)
      letter = t[0, 1]
      base = NOTE_BASE[letter]
      return nil if base.nil?
      rest = t[1, t.size - 1].to_s
      accidental = 0
      first = rest[0, 1]
      if first == '#'
        accidental = 1
        rest = rest[1, rest.size - 1].to_s
      elsif first == 'b' && rest.size > 1
        accidental = -1
        rest = rest[1, rest.size - 1].to_s
      end
      return nil unless all_digits?(rest)
      octave = rest.to_i
      midi = (12 * (octave + 1)) + base + accidental
      440.0 * (2.0 ** ((midi - 69) / 12.0))
    end

    # A pattern into events: [[kind, value, steps], ...] where kind is
    # :note, :rest or :drum.
    def parse(pattern)
      out = []
      tokens_of(pattern).each do |token|
        name = token
        steps = 1
        colon = token.index(':')
        if colon
          name = token[0, colon].to_s
          len = token[colon + 1, token.size - colon - 1].to_s
          steps = len.to_i
          steps = 1 if steps < 1
        end
        out << event_for(name, steps)
      end
      out
    end

    # Total steps in a parsed pattern.
    def steps_of(events)
      total = 0
      events.each { |e| total += e[2] }
      total
    end

    # --- rendering -------------------------------------------------------

    # Render a tune spec into { rate:, intro:, loop:, seconds:,
    # loop_seconds:, steps: }. `intro` is nil unless loop: was given.
    def render(spec)
      spec ||= {}
      bpm = (spec[:bpm] || 120).to_f
      bpm = 120.0 if bpm <= 0.0
      step_seconds = 60.0 / bpm / STEPS_PER_BEAT
      voices = collect_voices(spec)
      events = voices.map { |v| [v, parse(v[:pattern])] }

      total_steps = 0
      events.each do |pair|
        s = steps_of(pair[1])
        total_steps = s if s > total_steps
      end
      total_steps = 1 if total_steps < 1
      total = (total_steps * step_seconds * RATE).to_i
      total = 1 if total < 1
      buf = Array.new(total, 0.0)

      events.each do |pair|
        voice = pair[0]
        offset = 0
        pair[1].each do |event|
          len = (event[2] * step_seconds * RATE).to_i
          len = 1 if len < 1
          if event[0] == :note
            render_note buf, offset, len, event[1], voice
          elsif event[0] == :drum
            render_drum buf, offset, event[1], voice
          end
          offset += len
        end
      end

      master = (spec[:gain] || 0.9).to_f
      buf.map! do |v|
        v = v * master
        v > 1.0 ? 1.0 : (v < -1.0 ? -1.0 : v)
      end

      # loop: <step> splits the tune into an intro that plays once and a body
      # that repeats. A loop point at or past the last step would leave
      # nothing after the intro, so it is a whole-tune loop: no intro, and
      # the whole buffer repeats.
      loop_step = spec[:loop]
      cut = loop_step ? (loop_step.to_i * step_seconds * RATE).to_i : 0
      if cut > 0 && cut < total
        intro = buf[0, cut]
        body = buf[cut, total - cut]
        { rate: RATE, intro: intro, loop: body,
          seconds: total.to_f / RATE,
          loop_seconds: body.size.to_f / RATE,
          steps: total_steps }
      else
        { rate: RATE, intro: nil, loop: buf,
          seconds: total.to_f / RATE,
          loop_seconds: total.to_f / RATE,
          steps: total_steps }
      end
    end

    private

    def all_digits?(s)
      return false if s.nil? || s.empty?
      i = 0
      while i < s.size
        c = s[i, 1]
        return false if c < '0' || c > '9'
        i += 1
      end
      true
    end

    def tokens_of(pattern)
      return [] if pattern.nil?
      list = if pattern.is_a?(Array)
               pattern.map { |p| p.to_s }
             else
               pattern.to_s.split(' ')
             end
      list.reject { |t| t.empty? }
    end

    def event_for(name, steps)
      return [:rest, nil, steps] if RESTS.include?(name)
      return [:drum, drum_kind(name), steps] if drum_kind(name)
      freq = note_freq(name)
      return [:note, freq, steps] if freq
      [:rest, nil, steps]
    end

    def drum_kind(name)
      case name
      when 'k' then :kick
      when 's' then :snare
      when 'h', 'x' then :hat
      when 'o' then :open_hat
      else nil
      end
    end

    # Every voice in a spec, as { pattern:, wave:, duty:, gain: }.
    def collect_voices(spec)
      out = []
      VOICES.each_key do |name|
        raw = spec[name]
        next if raw.nil?
        out << voice_spec(name, raw)
      end
      if spec[:voices]
        spec[:voices].each { |name, raw| out << voice_spec(name, raw) }
      end
      out
    end

    def voice_spec(name, raw)
      base = VOICES[name.to_sym] || { wave: :square, duty: 0.5, gain: 0.25 }
      spec = base.dup
      if raw.is_a?(Hash)
        raw.each { |k, v| spec[k] = v }
      else
        spec[:pattern] = raw
      end
      spec[:pattern] = '' if spec[:pattern].nil?
      spec
    end

    # One note, mixed into buf at sample offset `start`.
    def render_note(buf, start, len, freq, voice)
      wave = WAVE_IDS[voice[:wave]] || 0
      duty = (voice[:duty] || 0.5).to_f
      vol = (voice[:gain] || 0.3).to_f
      attack = (0.004 * RATE).to_i
      attack = 1 if attack < 1
      decay = (0.06 * RATE).to_i
      decay = 1 if decay < 1
      release = (0.02 * RATE).to_i
      release = 1 if release < 1
      sustain = voice[:sustain].nil? ? 0.75 : voice[:sustain].to_f
      inc = freq.to_f / RATE
      size = buf.size
      phase = 0.0
      held = 0.0
      tau = 2 * Math::PI
      i = 0
      while i < len
        idx = start + i
        break if idx >= size
        env = if i < attack
                i.to_f / attack
              elsif i < (attack + decay)
                1.0 - ((1.0 - sustain) * ((i - attack).to_f / decay))
              else
                sustain
              end
        tail = len - i
        env = env * (tail.to_f / release) if tail < release
        if wave == 0
          v = phase < duty ? vol : -vol
        elsif wave == 1
          v = ((4 * (phase - 0.5).abs) - 1) * vol
        elsif wave == 2
          v = ((2 * phase) - 1) * vol
        elsif wave == 3
          v = Math.sin(tau * phase) * vol
        else
          v = held * vol
        end
        buf[idx] += v * env
        phase += inc
        if phase >= 1.0
          phase -= 1.0
          held = (rand * 2) - 1
        end
        i += 1
      end
    end

    # One drum hit, mixed into buf at sample offset `start`.
    def render_drum(buf, start, kind, voice)
      vol = (voice[:gain] || 0.34).to_f
      size = buf.size
      case kind
      when :kick
        len = (0.11 * RATE).to_i
        phase = 0.0
        i = 0
        while i < len
          idx = start + i
          break if idx >= size
          t = i.to_f / len
          freq = 160.0 - (115.0 * t)
          env = 1.0 - t
          buf[idx] += Math.sin(2 * Math::PI * phase) * vol * env
          phase += freq / RATE
          phase -= 1.0 if phase >= 1.0
          i += 1
        end
      when :snare
        len = (0.10 * RATE).to_i
        held = 0.0
        phase = 0.0
        i = 0
        while i < len
          idx = start + i
          break if idx >= size
          t = i.to_f / len
          env = 1.0 - t
          if (i % 6) == 0
            held = (rand * 2) - 1
          end
          tone = phase < 0.5 ? 0.4 : -0.4
          buf[idx] += ((held * 0.8) + (tone * (1.0 - t))) * vol * env
          phase += 190.0 / RATE
          phase -= 1.0 if phase >= 1.0
          i += 1
        end
      else
        long = kind == :open_hat
        len = ((long ? 0.14 : 0.03) * RATE).to_i
        held = 0.0
        i = 0
        while i < len
          idx = start + i
          break if idx >= size
          t = i.to_f / len
          env = 1.0 - t
          held = (rand * 2) - 1 if (i % 2) == 0
          buf[idx] += held * vol * env * 0.7
          i += 1
        end
      end
    end
  end
end
