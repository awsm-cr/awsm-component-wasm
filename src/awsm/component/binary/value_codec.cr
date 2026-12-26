module Awsm::Component::Binary
  # Decodes the constants of value definitions, whose shape depends on their
  # type.
  module ValueDecoder
    extend self

    # Decodes a constant of a type. Raises `Awsm::Error::ParseError` if the bytes
    # are anything but one value of that type.
    def decode(encoded : Bytes, type : Types::ValueType) : AST::Literal
      reader = Reader.new(encoded)
      value = read(reader, type)
      reader.fail("unexpected data after the value") unless reader.eof?
      value
    end

    private def read(reader : Reader, type : Types::ValueType) : AST::Literal
      case type
      when Types::PrimitiveType then primitive(reader, type.kind)
      when Types::RecordType    then list(type.fields) { |field| read(reader, field.type) }
      when Types::TupleType     then list(type.types) { |item| read(reader, item) }
      when Types::VariantType   then variant(reader, type.cases.size) { |index| type.cases[index].type }
      when Types::UnionType     then variant(reader, type.cases.size) { |index| type.cases[index].type }
      when Types::EnumType      then variant(reader, type.labels.size) { }
      when Types::OptionType    then variant(reader, 2) { |index| type.type if index == 1 }
      when Types::ResultType    then variant(reader, 2) { |index| index == 0 ? type.ok : type.error }
      when Types::FlagsType     then flags(reader, type.labels.size)
      when Types::ListType
        length = type.length
        # Elements may be given by less than a byte only in fixed-length lists,
        # whose expansion validation has bounded.
        items = length ? Array(AST::Literal).new(Math.min(length, 1024_u32)) : nil
        return AST::LiteralList.new(reader.vector { read(reader, type.element).as(AST::Literal) }) unless items && length
        length.times { items << read(reader, type.element) }
        AST::LiteralList.new(items)
      when Types::MapType
        AST::LiteralList.new(reader.vector do
          AST::LiteralList.new([read(reader, type.key), read(reader, type.value)] of AST::Literal).as(AST::Literal)
        end)
      else
        raise ::Awsm::Error::ValidationError.new("type #{type} has no constants")
      end
    end

    private def list(types : Array(T), & : T -> AST::Literal) : AST::LiteralList forall T
      AST::LiteralList.new(types.map { |type| (yield type).as(AST::Literal) })
    end

    # The block returns the type of what comes with the case of an index.
    private def variant(reader : Reader, cases : Int32, & : UInt32 -> Types::ValueType?) : AST::LiteralCase
      index = reader.u32
      reader.fail("invalid case index #{index}") if index >= cases
      AST::LiteralCase.new(index, (yield index).try { |type| read(reader, type) })
    end

    private def flags(reader : Reader, count : Int32) : AST::LiteralFlags
      bits = 0_u32
      reader.bytes((count + 7) // 8).each_with_index { |byte, i| bits |= byte.to_u32 << (8 * i) }
      reader.fail("flags value has unknown bits set") if count < 32 && bits >> count != 0
      AST::LiteralFlags.new(bits)
    end

    private def primitive(reader : Reader, kind : AST::Primitive) : AST::Literal
      case kind
      in .bool?   then reader.flag("bool value")
      in .u8?     then reader.byte
      in .s8?     then reader.byte.to_i8!
      in .u16?    then reader.unsigned(16).to_u16
      in .s16?    then reader.signed(16).to_i16
      in .u32?    then reader.u32
      in .s32?    then reader.signed(32).to_i32
      in .u64?    then reader.unsigned(64)
      in .s64?    then reader.signed(64)
      in .f32?    then float(reader, Float32, 0x7fc0_0000_u32)
      in .f64?    then float(reader, Float64, 0x7ff8_0000_0000_0000_u64)
      in .char?   then char(reader)
      in .string? then reader.name
      in .error_context?
        raise ::Awsm::Error::ValidationError.new("type error-context has no constants")
      end
    end

    private def float(reader : Reader, type : T.class, canonical_nan : U) : T forall T, U
      value = IO::ByteFormat::LittleEndian.decode(T, reader.bytes(sizeof(T)))
      reader.fail("NaN value is not canonical") if value.nan? && value.unsafe_as(U) != canonical_nan
      value
    end

    private def char(reader : Reader) : Char
      leading = reader.peek
      size = leading < 0x80 ? 1 : leading < 0xe0 ? 2 : leading < 0xf0 ? 3 : 4
      text = String.new(reader.bytes(size))
      reader.fail("malformed UTF-8 encoding") unless text.valid_encoding? && text.size == 1
      text[0]
    end
  end

  # Encodes constants for value definitions.
  module ValueEncoder
    extend self

    # Encodes a constant that `ValueDecoder.decode` returned for the same type,
    # or an equivalent one.
    def encode(value : AST::Literal, type : Types::ValueType) : Bytes
      writer = Writer.new
      write(writer, value, type)
      writer.to_slice
    end

    private def write(writer : Writer, value : AST::Literal, type : Types::ValueType) : Nil
      case value
      in Bool         then writer.flag(value)
      in Int8         then writer.byte(value.to_u8!)
      in UInt8        then writer.byte(value)
      in Int16, Int32 then writer.signed(value.to_i64)
      in Int64        then writer.signed(value)
      in UInt16, UInt32
        writer.unsigned(value.to_u64)
      in UInt64 then writer.unsigned(value)
      in Float32
        writer.core.write_u32_le(value.nan? ? 0x7fc0_0000_u32 : value.unsafe_as(UInt32))
      in Float64
        writer.core.write_u64_le(value.nan? ? 0x7ff8_0000_0000_0000_u64 : value.unsafe_as(UInt64))
      in Char             then writer.bytes(value.to_s.to_slice)
      in String           then writer.name(value)
      in AST::LiteralList then list(writer, value.items, type)
      in AST::LiteralCase
        writer.u32(value.index)
        payload = value.payload
        write(writer, payload, payload_type(type, value.index)) unless payload.nil?
      in AST::LiteralFlags
        count = type.as?(Types::FlagsType).try(&.labels.size) || mismatch(type)
        ((count + 7) // 8).times { |i| writer.byte((value.bits >> (8 * i)).to_u8!) }
      end
    end

    private def list(writer : Writer, items : Array(AST::Literal), type : Types::ValueType) : Nil
      case type
      when Types::RecordType then items.zip(type.fields) { |item, field| write(writer, item, field.type) }
      when Types::TupleType  then items.zip(type.types) { |item, element| write(writer, item, element) }
      when Types::ListType
        writer.count(items.size) unless type.length
        items.each { |item| write(writer, item, type.element) }
      when Types::MapType
        entry = Types::TupleType.new([type.key, type.value])
        writer.vector(items) { |item| write(writer, item, entry) }
      else mismatch(type)
      end
    end

    private def payload_type(type : Types::ValueType, index : UInt32) : Types::ValueType
      payload = case type
                when Types::VariantType then type.cases[index]?.try(&.type)
                when Types::UnionType   then type.cases[index]?.try(&.type)
                when Types::OptionType  then type.type
                when Types::ResultType  then index == 0 ? type.ok : type.error
                end
      payload || mismatch(type)
    end

    private def mismatch(type : Types::ValueType) : NoReturn
      raise ::Awsm::Error::ValidationError.new("constant does not match type #{type}")
    end
  end
end
