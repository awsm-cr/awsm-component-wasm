require "awsm-component-ast"
require "./reader"

# Binary encoding and decoding primitives for the WebAssembly Component Model.
#
# ```
# reader = Awsm::Component::Binary::ComponentReader.new(bytes)
# valtype = Awsm::Component::Binary::TypeDecoder.new(reader).decode_valtype
# ```
module Awsm::Component::Binary
  # Decoder for WebAssembly Component Model value types from binary format.
  #
  # Decodes component types from their binary representation into AST structures.
  # Component types include primitives, compound types (records, variants, tuples,
  # flags, enums), parameterized types (lists, options, results), and resource
  # handles (`own`, `borrow`).
  #
  # ## Type Encoding
  #
  # Each type starts with a single-byte opcode (from `ComponentValType`),
  # followed by type-specific data:
  #
  # - **Primitives**: Just the opcode (e.g., `0x7f` for `bool`)
  # - **Records**: Opcode + vector of `(name, type)` pairs
  # - **Variants**: Opcode + vector of `(name, optional type)` pairs
  # - **Lists**: Opcode + element type
  # - **Options**: Opcode + inner `some` type
  # - **Results**: Opcode + `ok` type + `error` type
  #
  # ## Usage
  #
  # ```
  # reader = Awsm::Component::Binary::ComponentReader.new(Bytes[0x73])
  # decoder = Awsm::Component::Binary::TypeDecoder.new(reader)
  # valtype = decoder.decode_valtype # => PrimitiveType::String
  # ```
  # :nodoc:
  class TypeDecoder
    @reader : ComponentReader

    # Creates a new `TypeDecoder` that reads encoded types from `@reader`.
    def initialize(@reader : ComponentReader)
    end

    # Decodes a single component value type from the underlying reader.
    #
    # Reads the leading `ComponentValType` opcode byte and recursively decodes
    # any nested types for compound or parameterized types.
    #
    # Returns the decoded `ComponentType`. Raises `ComponentError` if an
    # unsupported opcode is encountered.
    #
    # ```
    # reader = Awsm::Component::Binary::ComponentReader.new(Bytes[0x70, 0x73])
    # decoder = Awsm::Component::Binary::TypeDecoder.new(reader)
    # list_type = decoder.decode_valtype # => ListType(PrimitiveType::String)
    # ```
    def decode_valtype : ComponentType
      opcode_byte = @reader.read_byte
      opcode = ComponentValType.from_value(opcode_byte)

      case opcode
      # Primitive types
      when .bool?
        PrimitiveType::Bool
      when .s8?
        PrimitiveType::S8
      when .u8?
        PrimitiveType::U8
      when .s16?
        PrimitiveType::S16
      when .u16?
        PrimitiveType::U16
      when .s32?
        PrimitiveType::S32
      when .u32?
        PrimitiveType::U32
      when .s64?
        PrimitiveType::S64
      when .u64?
        PrimitiveType::U64
      when .f32?
        PrimitiveType::F32
      when .f64?
        PrimitiveType::F64
      when .char?
        PrimitiveType::Char
      when .string?
        PrimitiveType::String
        # Constructed types
      when .record?
        decode_record
      when .variant?
        decode_variant
      when .list?
        decode_list
      when .tuple?
        decode_tuple
      when .flags?
        decode_flags
      when .enum?
        decode_enum
      when .option?
        decode_option
      when .result?
        decode_result
      when .own?
        decode_own
      when .borrow?
        decode_borrow
      else
        raise ComponentError.new("Unsupported component value type: 0x#{opcode_byte.to_s(16)}")
      end
    end

    # Decode a record type
    private def decode_record : RecordType
      fields = @reader.read_vec do
        name = @reader.read_name
        field_type = decode_valtype
        RecordField.new(name, field_type)
      end
      RecordType.new(fields)
    end

    # Decode a variant type
    private def decode_variant : VariantType
      cases = @reader.read_vec do
        name = @reader.read_name
        # Variant cases can have optional types
        has_type = @reader.read_byte
        case_type = has_type == 1 ? decode_valtype : nil
        VariantCase.new(name, case_type)
      end
      VariantType.new(cases)
    end

    # Decode a list type
    private def decode_list : ListType
      element_type = decode_valtype
      ListType.new(element_type)
    end

    # Decode a tuple type
    private def decode_tuple : TupleType
      types = @reader.read_vec do
        decode_valtype
      end
      TupleType.new(types)
    end

    # Decode a flags type
    private def decode_flags : FlagsType
      labels = @reader.read_vec do
        @reader.read_name
      end
      FlagsType.new(labels)
    end

    # Decode an enum type
    private def decode_enum : EnumType
      cases = @reader.read_vec do
        @reader.read_name
      end
      EnumType.new(cases)
    end

    # Decode an option type
    private def decode_option : OptionType
      some_type = decode_valtype
      OptionType.new(some_type)
    end

    # Decode a result type
    private def decode_result : ResultType
      ok_type = decode_valtype
      err_type = decode_valtype
      ResultType.new(ok_type, err_type)
    end

    # Decode an owned resource type
    private def decode_own : OwnType
      resource_idx = @reader.read_u32
      OwnType.new(resource_idx)
    end

    # Decode a borrowed resource type
    private def decode_borrow : BorrowType
      resource_idx = @reader.read_u32
      BorrowType.new(resource_idx)
    end
  end
end
