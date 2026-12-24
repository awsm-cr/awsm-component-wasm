module Awsm::Component::Binary
  # Decodes canonical definitions.
  #
  # :nodoc:
  module CanonReader
    extend self

    def canon(reader : Reader) : AST::CanonLift | AST::CoreFuncCanon
      opcode = reader.byte
      case opcode
      when 0x00
        reader.expect(0x00, "canonical function lift")
        AST::CanonLift.new(reader.u32, options(reader), reader.u32)
      when 0x01
        reader.expect(0x00, "canonical function lower")
        AST::CanonLower.new(reader.u32, options(reader))
      when 0x06       then AST::CanonSubtaskCancel.new(reader.flag("async"))
      when 0x09       then AST::CanonTaskReturn.new(TypeReader.result(reader), options(reader))
      when 0x0a, 0x0b then AST::CanonContext.new(opcode == 0x0b, reader.core(&.read_value_type), reader.u32)
      when 0x27       then AST::CanonThreadNewIndirect.new(reader.u32, reader.u32)
      when 0x40       then AST::CanonThreadSpawnRef.new(reader.flag("shared"), reader.u32)
      when 0x41       then AST::CanonThreadSpawnIndirect.new(reader.flag("shared"), reader.u32, reader.u32)
      when 0x42       then AST::CanonThreadParallelism.new(reader.flag("shared"))
      else                 builtin(reader, opcode)
      end
    end

    private def builtin(reader : Reader, opcode : UInt8) : AST::CoreFuncCanon
      if builtin = AST::SimpleBuiltin.from_value?(opcode)
        AST::CanonSimple.new(builtin)
      elsif builtin = AST::ThreadBuiltin.from_value?(opcode)
        reader.expect(0x00, "canonical built-in")
        AST::CanonThread.new(builtin)
      elsif builtin = AST::TypedBuiltin.from_value?(opcode)
        AST::CanonTyped.new(builtin, reader.u32)
      elsif builtin = AST::CopyBuiltin.from_value?(opcode)
        AST::CanonCopy.new(builtin, reader.u32, options(reader))
      elsif builtin = AST::CancelBuiltin.from_value?(opcode)
        AST::CanonCancel.new(builtin, reader.u32, reader.flag("async"))
      elsif builtin = AST::ErrorContextBuiltin.from_value?(opcode)
        AST::CanonErrorContext.new(builtin, options(reader))
      elsif builtin = AST::WaitableSetBuiltin.from_value?(opcode)
        reader.expect(0x00, "canonical built-in")
        AST::CanonWaitableSet.new(builtin, reader.u32)
      else
        reader.fail("invalid leading byte 0x#{opcode.to_s(16)} for canonical function")
      end
    end

    private def options(reader : Reader) : AST::CanonOptions
      encoding = nil
      async = false
      indices = {} of UInt8 => UInt32
      reader.vector do
        kind = reader.byte
        case kind
        when 0x00..0x02
          conflict("conflicting canonical options for string encoding") if encoding
          encoding = AST::StringEncoding.from_value(kind)
        when 0x06
          conflict("canonical option `async` is specified more than once") if async
          async = true
        when 0x03, 0x04, 0x05, 0x07
          conflict("canonical option `#{OPTION_NAMES[kind]}` is specified more than once") if indices.has_key?(kind)
          indices[kind] = reader.u32
        else
          reader.fail("invalid leading byte 0x#{kind.to_s(16)} for canonical option")
        end
        nil
      end
      AST::CanonOptions.new(encoding, indices[0x03]?, indices[0x04]?, indices[0x05]?, async, indices[0x07]?)
    end

    OPTION_NAMES = {0x03_u8 => "memory", 0x04_u8 => "realloc", 0x05_u8 => "post-return", 0x07_u8 => "callback"}

    # Well-formed, but rejected by validation, which never gets to see it since
    # the syntax tree holds each option once.
    private def conflict(message : String) : NoReturn
      raise ::Awsm::Error::ValidationError.new(message)
    end
  end
end
