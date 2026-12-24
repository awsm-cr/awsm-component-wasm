module Awsm::Component::Binary
  # Encodes canonical definitions.
  #
  # :nodoc:
  module CanonWriter
    extend self

    def canon(writer : Writer, canon : AST::CanonLift | AST::CoreFuncCanon) : Nil
      case canon
      in AST::CanonLift
        writer.byte(0x00)
        writer.byte(0x00)
        writer.u32(canon.core_func)
        options(writer, canon.options)
        writer.u32(canon.type_index)
      in AST::CanonLower
        writer.byte(0x01)
        writer.byte(0x00)
        writer.u32(canon.func)
        options(writer, canon.options)
      in AST::CanonTaskReturn
        writer.byte(0x09)
        TypeWriter.result(writer, canon.result)
        options(writer, canon.options)
      in AST::CanonSimple
        writer.byte(canon.builtin)
      in AST::CanonThread
        writer.byte(canon.builtin)
        writer.byte(0x00)
      in AST::CanonTyped
        writer.byte(canon.builtin)
        writer.u32(canon.type_index)
      in AST::CanonCopy
        writer.byte(canon.builtin)
        writer.u32(canon.type_index)
        options(writer, canon.options)
      in AST::CanonCancel
        writer.byte(canon.builtin)
        writer.u32(canon.type_index)
        writer.flag(canon.async)
      in AST::CanonErrorContext
        writer.byte(canon.builtin)
        options(writer, canon.options)
      in AST::CanonWaitableSet
        writer.byte(canon.builtin)
        writer.byte(0x00)
        writer.u32(canon.memory)
      in AST::CanonSubtaskCancel
        writer.byte(0x06)
        writer.flag(canon.async)
      in AST::CanonContext
        writer.byte(canon.set ? 0x0b_u8 : 0x0a_u8)
        writer.core.write_value_type(canon.type)
        writer.u32(canon.slot)
      in AST::CanonThreadNewIndirect
        writer.byte(0x27)
        writer.u32(canon.type_index)
        writer.u32(canon.table)
      in AST::CanonThreadSpawnRef
        writer.byte(0x40)
        writer.flag(canon.shared)
        writer.u32(canon.type_index)
      in AST::CanonThreadSpawnIndirect
        writer.byte(0x41)
        writer.flag(canon.shared)
        writer.u32(canon.type_index)
        writer.u32(canon.table)
      in AST::CanonThreadParallelism
        writer.byte(0x42)
        writer.flag(canon.shared)
      end
    end

    private def options(writer : Writer, options : AST::CanonOptions) : Nil
      indices = { {0x03_u8, options.memory}, {0x04_u8, options.realloc}, {0x05_u8, options.post_return}, {0x07_u8, options.callback} }
      writer.count(indices.count { |option| option[1] } + (options.string_encoding ? 1 : 0) + (options.async ? 1 : 0))
      options.string_encoding.try { |encoding| writer.byte(encoding) }
      writer.byte(0x06) if options.async
      indices.each do |kind, index|
        next unless index
        writer.byte(kind)
        writer.u32(index)
      end
    end
  end
end
