module Awsm::Component::Binary
  # :nodoc:
  # Cursor over a part of the input. Every read checks its bounds and raises
  # `Awsm::Error::ParseError` with the offset in the whole input.
  class Reader
    @position = 0

    def initialize(@bytes : Bytes, @base : Int32 = 0)
    end

    # Position in the whole input.
    def offset : Int32
      @base + @position
    end

    def eof? : Bool
      @position == @bytes.size
    end

    def remaining : Int32
      @bytes.size - @position
    end

    def fail(message : String) : NoReturn
      raise ::Awsm::Error::ParseError.new("#{message} (at offset 0x#{offset.to_s(16)})")
    end

    def peek : UInt8
      fail("unexpected end") if eof?
      @bytes[@position]
    end

    def byte : UInt8
      value = peek
      @position += 1
      value
    end

    def bytes(count : Int) : Bytes
      fail("unexpected end") if count > remaining
      slice = @bytes[@position, count]
      @position += count.to_i32
      slice
    end

    # Requires the byte to come next.
    def expect(value : UInt8, what : String) : Nil
      actual = peek
      fail("invalid byte 0x#{actual.to_s(16)} for #{what}") unless actual == value
      @position += 1
    end

    # Decodes a byte as a member of an enum.
    def enum_byte(type : T.class, what : String) : T forall T
      value = peek
      member = T.from_value?(value) || fail("invalid leading byte 0x#{value.to_s(16)} for #{what}")
      @position += 1
      member
    end

    # A byte that is 0 or 1.
    def flag(what : String) : Bool
      value = peek
      fail("invalid leading byte 0x#{value.to_s(16)} for #{what}") if value > 1
      @position += 1
      value == 1
    end

    # An unsigned LEB128 number of the given width.
    def unsigned(bits : Int32) : UInt64
      result = 0_u64
      shift = 0
      loop do
        value = byte
        left = bits - shift
        fail(left > 0 ? "integer too large" : "integer representation too long") if left < 7 && (left <= 0 || (value & 0x7f) >> left != 0 || value & 0x80 != 0)
        result |= (value & 0x7f).to_u64 << shift
        return result if value & 0x80 == 0
        shift += 7
      end
    end

    # A signed LEB128 number of the given width.
    def signed(bits : Int32) : Int64
      result = 0_i64
      shift = 0
      loop do
        value = byte
        left = bits - shift
        if left < 7
          # What does not fit must repeat the sign, and nothing may follow.
          rest = (value << 1).to_i8! >> left
          fail("integer representation too long") if left <= 0 || value & 0x80 != 0
          fail("integer too large") unless rest == 0 || rest == -1
        end
        result |= (value & 0x7f).to_i64 << shift
        shift += 7
        next unless value & 0x80 == 0
        result |= -1_i64 << shift if shift < 64 && value & 0x40 != 0
        return result
      end
    end

    def u32 : UInt32
      unsigned(32).to_u32
    end

    def name : String
      size = u32
      text = String.new(bytes(size))
      fail("malformed UTF-8 encoding") unless text.valid_encoding?
      text
    end

    # Elements to make room for before any was read. Sequences can be nested, and
    # each may claim to be as long as the rest of the input.
    private INITIAL_CAPACITY = 256

    # A length-prefixed sequence. Elements take at least a byte each, which
    # bounds the length.
    def vector(& : -> T) : Array(T) forall T
      count = u32
      fail("unexpected end: length out of bounds") if count > remaining
      Work.spend(count)
      items = Array(T).new(Math.min(count, INITIAL_CAPACITY))
      count.times { items << yield }
      items
    end

    # An optional item, preceded by a byte telling whether it is there.
    def optional(what : String, & : -> T) : T? forall T
      flag(what) ? yield : nil
    end

    # A size-prefixed part as a reader of its own.
    def sized : Reader
      size = u32
      start = offset
      Reader.new(bytes(size), start)
    end

    # Runs the block with a reader of the core binary format at this position.
    def core(& : ::Awsm::Binary::Reader -> T) : T forall T
      reader = ::Awsm::Binary::Reader.new(@bytes[@position..])
      result = yield reader
      @position += reader.position.to_i32
      result
    end
  end
end
