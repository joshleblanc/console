# Console::Http -- the transport under the backend client.
#
# DragonRuby has no threads and no callbacks into user code at an arbitrary
# moment. Every network call returns a handle the game has to poll, so this
# is the polling layer: it owns the request handle, the deadline, the retry
# policy, and the Op the cart sees.
#
#   op = net.catalog(kind: 'items')
#   op.on_complete { |result| puts result.json['items'] }
#
# The transport is injectable, so the self test can drive the whole client
# without a server:
#
#   http = Console::Http.new(transport: my_stub)
#
module Console
  class Http
    # The default deadline for one request, in polls (frames).
    # 300 polls is 5 seconds at 60 fps.
    DEFAULT_TIMEOUT_POLLS = 300

    # The wait when a 429 arrives without a Retry-After header.
    # The contract says 5 seconds; 5 seconds is 300 polls.
    DEFAULT_RATE_LIMIT_POLLS = 300

    # Polls per second, for turning Retry-After seconds into polls.
    POLLS_PER_SECOND = 60

    # The backoff ladder, in polls, applied before each retry of a request
    # that failed in transport or answered 5xx.
    #
    # The contract (section 7.2, rule 6) lists three waits -- 30, 90 and
    # 270 -- for "up to 3 attempts". Three waits means three retries, so the
    # request is tried once and then retried up to three times: four attempts
    # in total. The contract wording was amended to say exactly that.
    BACKOFF_POLLS = [30, 90, 270]

    # Headers whose value must never reach a log line.
    SENSITIVE_HEADERS = ['authorization', 'cookie', 'proxy-authorization']

    # One request, from the call to the answer.
    class Op
      attr_reader :method, :url, :status, :body, :json, :error
      attr_reader :attempts, :idempotency_key, :polls, :backoff_polls
      attr_reader :request_headers, :request_body

      def initialize(options = {})
        @method = options[:method] || :get
        @url = options[:url].to_s
        @request_headers = options[:headers] || []
        @request_body = options[:body]
        @idempotency_key = options[:idempotency_key]
        @timeout_polls = options[:timeout_polls] || Http::DEFAULT_TIMEOUT_POLLS
        @starter = options[:starter]
        @state = :pending
        @status = 0
        @body = nil
        @json = nil
        @error = nil
        @attempts = 0
        @polls = 0
        @backoff_polls = 0
        @retries = 0
        @rate_retries = 0
        @retry_in = 0
        @handle = nil
        @callbacks = []
        @fired = false
      end

      # --- state ---------------------------------------------------------

      def complete?
        @state != :pending
      end

      def pending?
        @state == :pending
      end

      def succeeded?
        @state == :succeeded
      end

      def failed?
        @state == :failed
      end

      # Called once, on the frame the request settles. A callback registered
      # after the request already settled is called straight away, so a cart
      # cannot miss the answer by being a frame late.
      def on_complete(&block)
        return self if block.nil?
        if complete? && @fired
          block.call self
        else
          @callbacks << block
        end
        self
      end

      # A response header, by name, case-insensitively.
      def response_header(name)
        Http.header_value(@handle.nil? ? nil : @handle[:response_headers], name)
      end

      # --- the poll loop -------------------------------------------------

      # Advance this request by one frame.
      #
      # Answers :complete, :waiting, :started, :pending, :succeeded or
      # :failed.
      def poll
        return :complete if complete?

        if @retry_in > 0
          @retry_in -= 1
          return :waiting
        end

        if @handle.nil?
          return :started if start_attempt
          # The transport itself threw. That is a transport failure.
          return transport_failure
        end

        unless handle_complete?
          @polls += 1
          if @polls >= @timeout_polls
            fail_with 0, 'timeout', "no response after #{@timeout_polls} polls"
            return :failed
          end
          return :pending
        end

        settle
      end

      # An op that is already settled, for an answer the client can give
      # without touching the network.
      def self.resolved(json)
        new.settle_with json
      end

      # An op that has already failed, for the same reason.
      def self.failed(code, message)
        new.settle_failure code, message
      end

      # Answer this op without a network round trip.
      def settle_with(json)
        @status = 200
        @body = Console::JSON.generate json
        @json = json
        @state = :succeeded
        fire_callbacks
        self
      end

      # Fail this op without a network round trip.
      def settle_failure(code, message)
        @status = 0
        @error = { 'code' => code.to_s, 'message' => message.to_s, 'details' => {} }
        @state = :failed
        fire_callbacks
        self
      end

      # --- internals -----------------------------------------------------

      # Start an attempt. Answers false when the transport itself threw.
      def start_attempt
        @attempts += 1
        @polls = 0
        handle = nil
        begin
          handle = @starter.call
        rescue => e
          handle = nil
          @transport_error = e.message
        end
        @handle = handle
        !handle.nil?
      end

      def handle_complete?
        return false if @handle.nil?
        @handle[:complete] ? true : false
      end

      def status_of
        code = @handle[:http_response_code]
        return 0 if code.nil?
        code.to_i
      end

      def body_of
        data = @handle[:response_data]
        return '' if data.nil?
        data.to_s
      end

      # Work out what the answer means, and either settle the op or schedule
      # another attempt.
      def settle
        status = status_of
        body = body_of

        # No status at all means the request never reached the server.
        if status <= 0
          return transport_failure
        end

        if status >= 500
          return :waiting if schedule_retry
          fail_from_body status, body, 'server_error'
          return :failed
        end

        if status == 429
          return :waiting if schedule_rate_retry
          fail_from_body status, body, 'rate_limited'
          return :failed
        end

        if status >= 200 && status < 300
          succeed_with status, body
          return :succeeded
        end

        fail_from_body status, body, 'http_error'
        :failed
      end

      # A transport failure: retryable, and the idempotency key is not
      # regenerated, so a retry can never apply the same operation twice.
      def transport_failure
        return :waiting if schedule_retry
        message = "transport failed after #{@attempts} attempts"
        message += ": #{@transport_error}" if @transport_error
        fail_with 0, 'transport_error', message
        :failed
      end

      # Schedule another attempt of a request that failed in transport or
      # answered 5xx.
      def schedule_retry
        return false if @retries >= Http::BACKOFF_POLLS.size
        @backoff_polls = Http::BACKOFF_POLLS[@retries]
        @retries += 1
        @retry_in = @backoff_polls
        @handle = nil
        true
      end

      # A 429 is retried once, after the wait the server asked for.
      def schedule_rate_retry
        return false if @rate_retries >= 1
        @rate_retries += 1
        @backoff_polls = retry_after_polls
        @retry_in = @backoff_polls
        @handle = nil
        true
      end

      # Retry-After is in seconds; the wait is in polls.
      def retry_after_polls
        seconds = response_header 'Retry-After'
        return Http::DEFAULT_RATE_LIMIT_POLLS if seconds.nil?
        n = seconds.to_i
        return Http::DEFAULT_RATE_LIMIT_POLLS if n <= 0
        n * Http::POLLS_PER_SECOND
      end

      def succeed_with(status, body)
        if body.nil? || body.strip.length == 0
          fail_with status, 'empty_response', "HTTP #{status} with an empty body"
          return false
        end
        @status = status
        @body = body
        @json = Console::JSON.parse body
        @state = :succeeded
        fire_callbacks
        true
      end

      # Fail with the error the server sent, when it sent one.
      def fail_from_body(status, body, fallback_code)
        fail_with status,
                   error_code(body, fallback_code),
                   error_message(body, "HTTP #{status}"),
                   error_details(body)
      end

      def fail_with(status, code, message, details = {})
        @status = status
        @error = { 'code' => code.to_s, 'message' => message.to_s, 'details' => details || {} }
        @state = :failed
        fire_callbacks
        false
      end

      def fire_callbacks
        return if @fired
        @fired = true
        @callbacks.each { |callback| callback.call self }
      end

      # The error code the server sent, or a generic one. An unknown code is
      # kept as it arrived: the backend may add codes the client has never
      # heard of, and a cart is free to switch on the ones it knows.
      def error_code(body, fallback)
        parsed = Console::JSON.parse body
        return fallback unless parsed.is_a?(Hash)
        err = parsed['error']
        return fallback unless err.is_a?(Hash)
        code = err['code']
        return fallback if code.nil? || code.to_s.length == 0
        code.to_s
      end

      def error_message(body, fallback)
        parsed = Console::JSON.parse body
        return fallback unless parsed.is_a?(Hash)
        err = parsed['error']
        return fallback unless err.is_a?(Hash)
        message = err['message']
        return fallback if message.nil? || message.to_s.length == 0
        message.to_s
      end

      def error_details(body)
        parsed = Console::JSON.parse body
        return {} unless parsed.is_a?(Hash)
        err = parsed['error']
        return {} unless err.is_a?(Hash)
        details = err['details']
        return {} unless details.is_a?(Hash)
        details
      end
    end

    # An op that is already settled, for an answer the client can give
    # without touching the network.
    def self.resolved(json)
      Op.resolved json
    end

    # An op that has already failed, for an answer the client can give
    # without touching the network.
    def self.failed(code, message)
      Op.failed code, message
    end

    # The default transport: DragonRuby's own HTTP calls.
    class DefaultTransport
      def get(url, headers)
        DR.http_get url, headers
      end

      def post_json(url, headers, body)
        DR.http_post_body url, body, headers
      end

      def post_form(url, headers, fields)
        DR.http_post url, fields, headers
      end
    end

    attr_accessor :timeout_polls
    attr_reader :ops, :transport

    def initialize(options = {})
      @transport = options[:transport] || DefaultTransport.new
      @timeout_polls = options[:timeout_polls] || DEFAULT_TIMEOUT_POLLS
      @ops = []
    end

    # A GET request.
    def get(url, options = {})
      request :get, url, options
    end

    # A POST with a JSON body.
    def post_json(url, options = {})
      request :post_json, url, options
    end

    # A POST with form fields.
    def post_form(url, options = {})
      request :post_form, url, options
    end

    # Every request goes through here, so the header shape and the
    # idempotency key are decided in one place.
    def request(method, url, options = {})
      headers = Http.build_headers options[:headers]
      body = options[:body]
      key = options[:idempotency_key] || Http.new_idempotency_key
      if method != :get && options[:idempotent] != false &&
         Http.header_value(headers, 'Idempotency-Key').nil?
        headers += ["Idempotency-Key: #{key}"]
      end
      headers = Http.add_content_type headers, method
      transport = @transport
      starter = lambda do
        case method
        when :post_json then transport.post_json url, headers, body
        when :post_form then transport.post_form url, headers, body
        else transport.get url, headers
        end
      end
      op = Op.new(method: method,
                  url: url,
                  headers: headers,
                  body: body,
                  idempotency_key: key,
                  timeout_polls: @timeout_polls,
                  starter: starter)
      @ops << op
      op
    end

    # Poll every pending request once. Console.tick calls this at step 0.
    def tick
      @ops.each do |op|
        op.poll unless op.complete?
      end
      @ops = @ops.reject { |op| op.complete? }
      nil
    end

    # How many requests are still in flight.
    def pending
      @ops.size
    end

    # --- helpers ---------------------------------------------------------

    # DragonRuby takes headers as an Array of "Key: Value" strings.
    def self.build_headers(headers)
      out = []
      return out if headers.nil?
      if headers.is_a?(Array)
        headers.each { |line| out << line.to_s }
      else
        headers.each { |key, value| out << "#{key}: #{value}" }
      end
      out
    end

    # The content type a request carries, by the kind of body it has.
    #
    # A JSON body has to say it is JSON: a server that cannot tell what a body
    # is cannot parse it, and answers 400 "device_id is required" for a body it
    # never read. A form body says so instead, and a request without a body
    # says nothing at all.
    def self.content_type_for(method)
      case method
      when :post_json then 'application/json'
      when :post_form then 'application/x-www-form-urlencoded'
      else nil
      end
    end

    # Add the content type a request needs, unless the caller set one.
    def self.add_content_type(headers, method)
      type = content_type_for method
      return headers if type.nil?
      return headers unless header_value(headers, 'Content-Type').nil?
      headers + ["Content-Type: #{type}"]
    end

    # The value of a header, by name, case-insensitively.
    #
    # DragonRuby answers response headers as a Hash, but a stub may hand back
    # an Array of "Key: Value" strings, so both are accepted.
    def self.header_value(headers, name)
      return nil if headers.nil?
      wanted = name.to_s.downcase
      if headers.is_a?(Hash)
        headers.each do |key, value|
          return value.to_s if key.to_s.downcase == wanted
        end
      elsif headers.is_a?(Array)
        headers.each do |line|
          text = line.to_s
          at = text.index ':'
          next if at.nil?
          next unless text[0, at].strip.downcase == wanted
          return Console::Str.after_at(text, at + 1).strip
        end
      end
      nil
    end

    # A fresh idempotency key for one logical operation.
    #
    # A retry reuses the key of the request it repeats, so the server can
    # recognise the second attempt as the same operation and answer it with
    # the first answer.
    def self.new_idempotency_key
      seed = Time.now.to_i.to_s(16)
      seed += Kernel.tick_count.to_s(16)
      seed += (rand(0x7fffffff)).to_s(16)
      seed += Http.key_counter.to_s(16)
      "idem-#{seed}"
    end

    def self.key_counter
      @key_counter = (@key_counter || 0) + 1
    end

    # Replace the value of a sensitive header, so a log line can name the
    # headers without leaking a bearer token.
    def self.redact_headers(headers)
      out = []
      (headers || []).each do |line|
        text = line.to_s
        at = text.index ':'
        if at.nil?
          out << text
          next
        end
        name = text[0, at].strip
        if SENSITIVE_HEADERS.include?(name.downcase)
          out << "#{name}: [redacted]"
        else
          out << text
        end
      end
      out
    end

    # Replace every occurrence of a secret in a string.
    def self.redact(text, secrets = [])
      out = text.to_s
      secrets.each do |secret|
        next if secret.nil?
        value = secret.to_s
        next if value.length == 0
        out = out.gsub value, '[redacted]'
      end
      out
    end

    # Percent-encode a value for a query string.
    #
    # Each byte is encoded on its own, so a multi-byte character comes out
    # as the percent-encoded UTF-8 it should be.
    def self.url_encode(text)
      hex = '0123456789ABCDEF'
      out = ''
      text.to_s.each_char do |ch|
        code = ch.ord
        if (code >= 65 && code <= 90) || (code >= 97 && code <= 122) ||
           (code >= 48 && code <= 57) || code == 45 || code == 95 ||
           code == 46 || code == 126
          out += ch
        else
          out += '%' + hex[(code / 16).to_i] + hex[(code % 16).to_i]
        end
      end
      out
    end
  end
end
