module Awsm::Component::Binary
  # Encodes core type definitions.
  #
  # :nodoc:
  module CoreTypeWriter
    extend self

    def type(writer : Writer, type : AST::CoreRecGroup | AST::CoreModuleType) : Nil
      case type
      in AST::CoreRecGroup
        # Distinguishes a non-final subtype from a module type.
        writer.byte(0x00) if type.types.size == 1 && !type.types[0].final?
        writer.core.write_rec_group(type.types)
      in AST::CoreModuleType
        writer.byte(0x50)
        writer.vector(type.declarations) { |declaration| module_declaration(writer, declaration) }
      end
    end

    private def module_declaration(writer : Writer, declaration : AST::CoreModuleDecl) : Nil
      case declaration
      in AST::CoreImportDecl
        writer.byte(0x00)
        writer.name(declaration.module_name)
        writer.name(declaration.name)
        extern_type(writer, declaration.type)
      in AST::CoreRecGroup
        writer.byte(0x01)
        writer.core.write_rec_group(declaration.types)
      in AST::CoreTypeAlias
        writer.byte(0x02)
        writer.byte(AST::CoreSort::Type)
        writer.byte(0x01)
        writer.u32(declaration.count)
        writer.u32(declaration.index)
      in AST::CoreExportDecl
        writer.byte(0x03)
        writer.name(declaration.name)
        extern_type(writer, declaration.type)
      end
    end

    private def extern_type(writer : Writer, type : AST::CoreExternType) : Nil
      case type
      in ::Awsm::AST::Import::FunctionImport
        writer.byte(0x00)
        writer.u32(type.type_idx)
      in ::Awsm::AST::Import::TableImport
        writer.byte(0x01)
        writer.core.write_table_type(type.table_type)
      in ::Awsm::AST::Import::MemoryImport
        writer.byte(0x02)
        writer.core.write_mem_type(type.mem_type)
      in ::Awsm::AST::Import::GlobalImport
        writer.byte(0x03)
        writer.core.write_global_type(type.global_type)
      in ::Awsm::AST::Import::TagImport
        writer.byte(0x04)
        writer.core.write_tag_type(type.tag_type)
      end
    end
  end
end
