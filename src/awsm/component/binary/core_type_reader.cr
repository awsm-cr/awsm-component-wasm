module Awsm::Component::Binary
  # Decodes core type definitions.
  #
  # :nodoc:
  module CoreTypeReader
    extend self

    def type(reader : Reader) : AST::CoreRecGroup | AST::CoreModuleType
      case reader.peek
      when 0x50
        reader.byte
        AST::CoreModuleType.new(reader.vector { module_declaration(reader) })
      when 0x00
        # Distinguishes a non-final subtype from a module type.
        reader.byte
        reader.fail("invalid leading byte for core type") unless reader.peek == 0x50
        rec_group(reader)
      else
        rec_group(reader)
      end
    end

    private def rec_group(reader : Reader) : AST::CoreRecGroup
      AST::CoreRecGroup.new(reader.core(&.read_rec_group))
    end

    private def module_declaration(reader : Reader) : AST::CoreModuleDecl
      leading = reader.byte
      case leading
      when 0x00 then AST::CoreImportDecl.new(reader.name, reader.name, extern_type(reader))
      when 0x01 then rec_group(reader)
      when 0x02
        reader.expect(AST::CoreSort::Type.value, "outer core type alias")
        reader.expect(0x01, "outer core type alias")
        AST::CoreTypeAlias.new(reader.u32, reader.u32)
      when 0x03 then AST::CoreExportDecl.new(reader.name, extern_type(reader))
      else           reader.fail("invalid leading byte 0x#{leading.to_s(16)} for module type declaration")
      end
    end

    private def extern_type(reader : Reader) : AST::CoreExternType
      leading = reader.byte
      case leading
      when 0x00 then ::Awsm::AST::Import::FunctionImport.new(reader.u32)
      when 0x01 then ::Awsm::AST::Import::TableImport.new(reader.core(&.read_table_type))
      when 0x02 then ::Awsm::AST::Import::MemoryImport.new(reader.core(&.read_mem_type))
      when 0x03 then ::Awsm::AST::Import::GlobalImport.new(reader.core(&.read_global_type))
      when 0x04 then ::Awsm::AST::Import::TagImport.new(reader.core(&.read_tag_type))
      else           reader.fail("invalid leading byte 0x#{leading.to_s(16)} for external kind")
      end
    end
  end
end
