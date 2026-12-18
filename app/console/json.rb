# Console::JSON -- JSON generation and parsing for mruby.
#
# mruby ships no JSON library. The console can parse (DR.parse_json) but
# cannot generate, and the backend client needs to send request bodies, so
# the generator is written here from scratch.
#
# Two mruby facts shape the code:
#
#   * There is no Regexp, so escaping is done by hand.
#   * String is byte-oriented: each_char yields bytes, not UTF-8 codepoints.
#     A multi-byte character therefore arrives as several one-byte strings,
#     and it is copied through untouched rather than escaped byte by byte --
#     escaping each byte of a UTF-8 sequence would corrupt it.
#
#   Console::JSON.generate({ a: 1 })    # => '{"a":1}'
#   Console::JSON.parse('{"a":1}')      # => {"a"=>1}
#
module Console
  module JSON
    extend self

    # Serialize a Ruby value into a JSON document.
    #
    # Hash keys are stringified, so a symbol key becomes its name.
    def generate(value)
      case value
      when Hash then generate_object value
      when Array then generate_array value
      when String then escape_string value
      when Integer then value.to_s
      when Float then generate_float value
      when TrueClass then 'true'
      when FalseClass then 'false'
      when NilClass then 'null'
      else escape_string value.to_s
      end
    end

    # Parse a JSON document.
    #
    # Answers nil when the text is not valid JSON: DR.parse_json answers nil
    # for malformed input rather than raising, and a truncated body is an
    # ordinary thing to meet on a flaky connection.
    def parse(text)
      return nil if text.nil?
      return text if text.is_a?(Hash) || text.is_a?(Array)
      str = text.to_s
      return nil if str.strip.length == 0
      begin
        DR.parse_json str
      rescue
        nil
      end
    end

    # --- pieces ---------------------------------------------------------

    def generate_object(hash)
      out = '{'
      first = true
      hash.each do |key, value|
        out += ',' unless first
        first = false
        out += escape_string key.to_s
        out += ':'
        out += generate value
      end
      out + '}'
    end

    def generate_array(list)
      out = '['
      first = true
      list.each do |value|
        out += ',' unless first
        first = false
        out += generate value
      end
      out + ']'
    end

    # A JSON string, quotes included.
    def escape_string(text)
      out = '"'
      text.to_s.each_char do |ch|
        code = ch.ord
        if ch == '"'
          out += '\\"'
        elsif ch == '\\'
          out += '\\\\'
        elsif code == 10
          out += '\\n'
        elsif code == 13
          out += '\\r'
        elsif code == 9
          out += '\\t'
        elsif code == 8
          out += '\\b'
        elsif code == 12
          out += '\\f'
        elsif code < 32
          out += unicode_escape code
        else
          out += ch
        end
      end
      out + '"'
    end

    # \u00XX, for a control character.
    def unicode_escape(code)
      hex = code.to_s(16)
      hex = ('0' * (4 - hex.length)) + hex if hex.length < 4
      '\\u' + hex
    end

    # A JSON number.
    #
    # mruby prints a whole float as "3.0" and a large one as "1.0e+20"; both
    # are valid JSON numbers. NaN and Infinity are not, so they become null.
    def generate_float(value)
      return 'null' if value.respond_to?(:nan?) && value.nan?
      return 'null' if value.respond_to?(:infinite?) && value.infinite?
      value.to_s
    end
  end
end
