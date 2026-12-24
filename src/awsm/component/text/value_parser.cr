module Awsm::Component::Text
  # Parses the constants of value definitions.
  #
  # :nodoc:
  class ValueParser
    @tokens : ::Awsm::Text::TokenStream

    def initialize(@scope : Scope)
      @tokens = @scope.tokens
    end

    # Reads a constant of the type and returns its binary encoding.
    def encoded(type : AST::ValType) : Bytes
      if @tokens.open?("binary")
        bytes = @tokens.strings
        @tokens.close
        return bytes
      end
      type = @scope.resolve(type)
      Binary::ValueEncoder.encode(value(type), type)
    end

    private def value(type : Types::ValueType) : AST::Literal
      case type
      when Types::PrimitiveType then primitive(type.kind)
      when Types::RecordType    then list("record") { type.fields.map { |field| value(field.type).as(AST::Literal) } }
      when Types::TupleType     then list("tuple") { type.types.map { |item| value(item).as(AST::Literal) } }
      when Types::ListType      then list(type)
      when Types::MapType       then map(type)
      when Types::VariantType   then variant("variant", type.cases.map { |item| {item.name, item.type.as(Types::ValueType?)} })
      when Types::UnionType     then variant("union", type.cases.map { |item| {item.name, item.type.as(Types::ValueType?)} })
      when Types::EnumType
        clause("enum") { AST::LiteralCase.new(label(type.labels)).as(AST::Literal) }
      when Types::OptionType
        return AST::LiteralCase.new(0_u32) if @tokens.keyword?("none")
        payload = clause("some") { value(type.type) }
        AST::LiteralCase.new(1_u32, payload)
      when Types::ResultType
        return AST::LiteralCase.new(@tokens.keyword == "ok" ? 0_u32 : 1_u32) if @tokens.peek.atom?("ok") || @tokens.peek.atom?("error")
        ok = @tokens.opening?("ok")
        expected = (ok ? type.ok : type.error) || mismatch(type)
        payload = clause(ok ? "ok" : "error") { value(expected) }
        AST::LiteralCase.new(ok ? 0_u32 : 1_u32, payload)
      when Types::FlagsType then flags(type.labels)
      else                       mismatch(type)
      end
    end

    # The value is well-formed, but not one of the type.
    private def mismatch(type : Types::ValueType) : NoReturn
      raise ::Awsm::Error::ValidationError.new("#{@tokens.location}: expected a constant of type #{type}, got #{@tokens.peek}")
    end

    private def clause(keyword : String, &)
      @tokens.open(keyword)
      result = yield
      @tokens.close
      result
    end

    private def list(keyword : String, & : -> Array(AST::Literal)) : AST::Literal
      AST::LiteralList.new(clause(keyword) { yield })
    end

    private def list(type : Types::ListType) : AST::Literal
      items = clause("list") { until_closing { value(type.element).as(AST::Literal) } }
      length = type.length
      mismatch(type) if length && length != items.size
      AST::LiteralList.new(items)
    end

    private def map(type : Types::MapType) : AST::Literal
      list("map") do
        until_closing { list("entry") { [value(type.key), value(type.value)] of AST::Literal }.as(AST::Literal) }
      end
    end

    private def until_closing(& : -> T) : Array(T) forall T
      items = [] of T
      until @tokens.closing?
        items << yield
      end
      items
    end

    private def label(labels : Array(String)) : UInt32
      token = @tokens.peek
      name = @tokens.name
      index = labels.index(name)
      raise ::Awsm::Error::ValidationError.new("#{@tokens.location(token)}: unknown label `#{name}`") unless index
      index.to_u32
    end

    private def variant(keyword : String, cases : Array({String, Types::ValueType?})) : AST::Literal
      clause(keyword) do
        index = label(cases.map(&.first))
        payload = cases[index][1].try { |type| value(type) }
        AST::LiteralCase.new(index, payload)
      end
    end

    private def flags(labels : Array(String)) : AST::Literal
      bits = 0_u32
      clause("flags") { until_closing { bits |= 1_u32 << label(labels) } }
      AST::LiteralFlags.new(bits)
    end

    private def primitive(kind : AST::Primitive) : AST::Literal
      case kind
      in .bool?          then boolean
      in .s8?            then signed(8).to_i8!
      in .s16?           then signed(16).to_i16!
      in .s32?           then signed(32).to_i32!
      in .s64?           then signed(64)
      in .u8?            then unsigned(UInt8::MAX).to_u8!
      in .u16?           then unsigned(UInt16::MAX).to_u16!
      in .u32?           then unsigned(UInt32::MAX).to_u32!
      in .u64?           then unsigned(UInt64::MAX)
      in .f32?           then canonical { @tokens.f32 }
      in .f64?           then canonical { @tokens.f64 }
      in .char?          then char
      in .string?        then @tokens.name
      in .error_context? then mismatch(Types.primitive(kind))
      end
    end

    private def boolean : Bool
      return true if @tokens.keyword?("true")
      @tokens.keyword?("false") ? false : @tokens.unexpected
    end

    private def signed(bits : Int32) : Int64
      token = @tokens.peek
      value = @tokens.integer(64).to_i64!
      limit = 1_i128 << (bits - 1)
      out_of_range(token) if !(-limit <= value < limit) || (value < 0) != token.text.starts_with?('-') && value != 0
      value
    end

    private def unsigned(max : Int) : UInt64
      token = @tokens.peek
      value = @tokens.integer(64)
      out_of_range(token) if value > max || (token.text.starts_with?('-') && value != 0)
      value
    end

    private def out_of_range(token : ::Awsm::Text::Token) : NoReturn
      raise ::Awsm::Error::ValidationError.new("#{@tokens.location(token)}: #{token} does not fit the type")
    end

    # There is a single NaN.
    private def canonical(& : -> T) : T forall T
      token = @tokens.peek
      value = yield
      @tokens.fail("only `nan` is allowed among NaN values", token) if value.nan? && !token.atom?("nan")
      value
    end

    # Reads `'c'`. The tokens of the core text format only allow some characters
    # there, so a string of one character is accepted as well.
    private def char : Char
      token = @tokens.next
      text = token.text
      if token.kind.string?
        return text[0] if text.valid_encoding? && text.size == 1
      elsif token.kind.atom? && text.size == 3 && text.starts_with?('\'') && text.ends_with?('\'')
        return text[1]
      end
      @tokens.fail("expected a character, found #{token}", token)
    end
  end
end
