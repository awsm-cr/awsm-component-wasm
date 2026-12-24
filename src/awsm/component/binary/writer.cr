module Awsm::Component::Binary
  # Appends encoded items to a buffer.
  #
  # :nodoc:
  class Writer
    @io = IO::Memory.new

    # :nodoc:
    getter core : ::Awsm::Binary::Writer { ::Awsm::Binary::Writer.new(@io) }

    def to_slice : Bytes
      @io.to_slice
    end

    def byte(value : UInt8) : Nil
      @io.write_byte(value)
    end

    def byte(value : Enum) : Nil
      byte(value.value.to_u8)
    end

    def flag(value : Bool) : Nil
      byte(value ? 1_u8 : 0_u8)
    end

    def bytes(value : Bytes) : Nil
      @io.write(value)
    end

    def unsigned(value : UInt64) : Nil
      while value >= 0x80
        byte((value & 0x7f).to_u8 | 0x80_u8)
        value >>= 7
      end
      byte(value.to_u8)
    end

    def signed(value : Int64) : Nil
      until -0x40 <= value < 0x40
        byte((value & 0x7f).to_u8 | 0x80_u8)
        value >>= 7
      end
      byte((value & 0x7f).to_u8)
    end

    def u32(value : UInt32) : Nil
      unsigned(value.to_u64)
    end

    # The number of something about to be written.
    def count(size : Int32) : Nil
      u32(size.to_u32)
    end

    def name(text : String) : Nil
      sized(text.to_slice)
    end

    def sized(value : Bytes) : Nil
      count(value.size)
      bytes(value)
    end

    # Writes what the block writes, preceded by its size.
    def sized(& : Writer ->) : Nil
      inner = Writer.new
      yield inner
      sized(inner.to_slice)
    end

    def vector(items : Array(T), & : T ->) : Nil forall T
      count(items.size)
      items.each { |item| yield item }
    end

    def optional(item : T?, & : T ->) : Nil forall T
      flag(!item.nil?)
      yield item unless item.nil?
    end
  end
end
