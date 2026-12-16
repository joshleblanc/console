# Console::Input -- one action vocabulary across keyboard, controller and
# pointer.
#
# A cart asks `input.pressed?(:accept)` and never has to care whether the
# player is on a keyboard, a gamepad, or a touchscreen. The snapshot is taken
# once at the top of the frame (see Input#snapshot) so repeated queries during
# a frame are cheap and consistent.
module Console
  class Input
    # Logical actions, mapped below. Extending ACTIONS is enough to add a
    # button everywhere.
    ACTIONS = %i[up down left right accept cancel pause
                action_1 action_2 action_3 action_4
                debug_toggle].freeze

    attr_reader :args
    attr_reader :actions
    attr_reader :text_buffer
    attr_accessor :text_enabled

    def initialize(args)
      @args = args
      @actions = {}
      @text_buffer = []
      @device = :keyboard
      @text_enabled = false
      @script_pointer = nil
      @script_actions = {}
      ACTIONS.each { |a| @actions[a] = new_action }
    end

    def new_action
      { held: false, pressed: false, released: false }
    end

    # Recompute the frame snapshot. Called once per tick by Console#tick.
    def refresh
      @actions.each_value do |a|
        a[:released] = a[:held]
        a[:pressed] = false
      end

      # Directional actions: DragonRuby already merges arrows + WASD + dpad +
      # left analog for these.
      set :up, args.inputs.up
      set :down, args.inputs.down
      set :left, args.inputs.left
      set :right, args.inputs.right

      # Keyboard confirm/cancel.
      k = args.inputs.keyboard
      confirm_key = k.key_down_or_held?(:enter) || k.key_down_or_held?(:space)
      cancel_key = k.key_down_or_held?(:escape) ||
                  k.key_down_or_held?(:backspace)
      confirm_press = k.key_down?(:enter) || k.key_down?(:space)
      cancel_press = k.key_down?(:escape) || k.key_down?(:backspace)

      # Controller confirm/cancel. `accept`/`cancel` are top-level properties,
      # but they are NOT valid arguments to the dynamic key lookups, so we
      # resolve the physical button instead and swap it on a Switch Pro pad
      # (which physically relabels a/b).
      @controller = args.inputs.controller_one
      accept_btn = c_accept_button
      cancel_btn = c_cancel_button
      set :accept, confirm_key || pad_held?(accept_btn), confirm_press || pad_down?(accept_btn)
      set :cancel, cancel_key || pad_held?(cancel_btn), cancel_press || pad_down?(cancel_btn)
      set :pause, k.key_down_or_held?(:escape) || pad_held?(:start)
      set :debug_toggle, k.key_down_or_held?(:f1)

      # Shoulder/menu buttons. Keyboard bindings stay clear of WASD, which
      # args.inputs already folds into the directions: binding W here made
      # every step up also fire action_2.
      set :action_1, k.key_down_or_held?(:q) || pad_held?(:l1)
      set :action_2, k.key_down_or_held?(:e) || pad_held?(:r1)
      set :action_3, pad_held?(:l2)
      set :action_4, pad_held?(:r2)

      refresh_pointer
      apply_script_actions

      @device = args.inputs.last_active || @device
      # DragonRuby warns if args.inputs.text is read without text input being
      # started, so only poll it while a cart has opted in.
      @text_buffer = @text_enabled ? args.inputs.text.to_a : []
    end

    # Start collecting typed characters. Required before `typed` returns
    # anything; on touch devices this raises the on-screen keyboard.
    def enable_text
      @text_enabled = true
      DR.start_text_input
    end

    def disable_text
      @text_enabled = false
      DR.stop_text_input
    end

    # --- queries ---------------------------------------------------------

    def held?(action)
      a = @actions[action]
      a ? a[:held] : false
    end

    def pressed?(action)
      a = @actions[action]
      a ? a[:pressed] : false
    end

    def released?(action)
      a = @actions[action]
      a && a[:released] && !a[:held] ? true : false
    end

    def any_pressed?(*list)
      list.flatten.each { |a| return true if pressed?(a) }
      false
    end

    # -1.0 .. 1.0, analog when available.
    def axis_x
      args.inputs.left_right_perc
    end

    def axis_y
      args.inputs.up_down_perc
    end

    def axis_vector
      { x: axis_x, y: axis_y }
    end

    def last_device
      @device
    end

    def controller_connected?
      args.inputs.controller_one.connected
    end

    # --- pointer ---------------------------------------------------------

    # A single pointer abstraction covering mouse and first touch point.
    # x/y are in screen space (logical pixels in pixel mode); use
    # camera.to_world for world coordinates.
    def pointer
      @pointer
    end

    def pointer_down?
      @pointer ? @pointer[:down] : false
    end

    def pointer_pressed?
      @pointer ? @pointer[:pressed] : false
    end

    def pointer_released?
      @pointer ? @pointer[:released] : false
    end

    def pointer_inside?(r)
      @pointer ? Geom.contains?(r, @pointer[:x], @pointer[:y]) : false
    end

    # True on the frame the pointer went down inside `r`.
    def clicked?(r)
      pointer_pressed? && pointer_inside?(r)
    end

    # --- scripted input --------------------------------------------------

    # Publish a pointer position and/or button state that outranks the
    # hardware for the next frames. This is how ./bin/look captures hover and
    # pressed states, and how a cart's own scripted intro can drive the same
    # widgets a player would.
    #
    #   script_pointer x: 200, y: 300
    #   script_pointer down: true          # one pressed frame, then held
    #   script_pointer down: false         # one released frame
    #   script_pointer pressed: true       # explicit edge with the same down
    def script_pointer(options = {})
      sp = @script_pointer ||= { active: false, x: 0.0, y: 0.0, down: false,
                                 pressed_pending: false, released_pending: false }
      sp[:active] = true
      sp[:x] = options[:x].to_f if options.key?(:x)
      sp[:y] = options[:y].to_f if options.key?(:y)
      if options.key?(:down)
        new_down = options[:down] ? true : false
        if new_down && !sp[:down]
          sp[:pressed_pending] = true
        elsif !new_down && sp[:down]
          sp[:released_pending] = true
        end
        sp[:down] = new_down
      end
      sp[:pressed_pending] = true if options[:pressed]
      sp[:released_pending] = true if options[:released]
      sp
    end

    def scripted_pointer?
      !@script_pointer.nil? && @script_pointer[:active]
    end

    def clear_script_pointer
      @script_pointer = nil
      nil
    end

    # Publish an action state (held/pressed/released) that outranks hardware.
    # `held:` edges produce pressed/released automatically; explicit
    # `pressed:`/`released:` flags deliver a single-frame edge.
    def script_action(action, options = {})
      key = action.to_sym
      st = @script_actions[key] ||= { held: false, pressed_pending: false,
                                      released_pending: false }
      if options.key?(:held)
        new_held = options[:held] ? true : false
        if new_held && !st[:held]
          st[:pressed_pending] = true
        elsif !new_held && st[:held]
          st[:released_pending] = true
        end
        st[:held] = new_held
      end
      if options[:pressed]
        st[:pressed_pending] = true
        st[:held] = true unless options.key?(:held)
      end
      if options[:released]
        st[:released_pending] = true
        st[:held] = false unless options.key?(:held)
      end
      st
    end

    def clear_script_action(action)
      @script_actions.delete action.to_sym
      nil
    end

    def clear_script_input
      @script_pointer = nil
      @script_actions = {}
      nil
    end

    # --- text ------------------------------------------------------------

    # Characters typed since the last frame (requires DR.start_text_input).
    def typed
      @text_buffer
    end

    def text_entered?(ch = nil)
      return false if @text_buffer.size == 0
      return true if ch.nil?
      @text_buffer.include?(ch)
    end

    private

    def set(action, held, pressed = nil)
      a = @actions[action]
      return unless a
      was_held = a[:held]
      if held
        a[:held] = true
        a[:pressed] = pressed.nil? ? !was_held : pressed
      else
        a[:held] = false
        a[:pressed] = false
      end
    end

    # A Nintendo Switch Pro Controller relabels a/b, so the confirm button is
    # physically `b` on that pad and `a` everywhere else.
    def switch_pro?
      name = @controller.name.to_s.downcase
      name.include?('switch') && name.include?('pro')
    end

    def c_accept_button
      switch_pro? ? :b : :a
    end

    def c_cancel_button
      switch_pro? ? :a : :b
    end

    # Dynamic key lookups raise for buttons a given pad does not expose, and a
    # disconnected pad has no keys at all. Both are normal, not errors.
    def pad_held?(button)
      @controller.key_down_or_held?(button)
    rescue
      false
    end

    def pad_down?(button)
      @controller.key_down?(button)
    rescue
      false
    end

    def refresh_pointer
      if @script_pointer && @script_pointer[:active]
        sp = @script_pointer
        @pointer = { x: sp[:x], y: sp[:y], down: sp[:down],
                     pressed: sp[:pressed_pending],
                     released: sp[:released_pending] }
        sp[:pressed_pending] = false
        sp[:released_pending] = false
        return
      end
      m = args.inputs.mouse
      x = m.x
      y = m.y
      if m.respond_to?(:has_focus) && !m.has_focus
        finger = args.inputs.finger_left
        if finger
          x = finger.x
          y = finger.y
        end
      end
      down = m.button_left
      pressed = m.key_down.left
      released = m.key_up.left
      # Pixel mode: the pointer is reported in LOGICAL pixels -- the pixel
      # under the device point -- so it can be compared with the rects a cart
      # builds. A scripted pointer is already written in the cart's own
      # coordinates and passes through untouched.
      if Pixel.on?
        logical = Pixel.to_logical(x, y)
        x = logical[0]
        y = logical[1]
      end
      @pointer = { x: x, y: y, down: down, pressed: pressed, released: released }
    end

    def apply_script_actions
      @script_actions.each do |action, st|
        a = @actions[action]
        next unless a
        a[:held] = st[:held]
        a[:pressed] = st[:pressed_pending]
        a[:released] = st[:released_pending]
        st[:pressed_pending] = false
        st[:released_pending] = false
      end
    end
  end
end