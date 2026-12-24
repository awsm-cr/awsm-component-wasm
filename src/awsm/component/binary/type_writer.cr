module Awsm::Component::Binary
  # Encodes type definitions, and what else can occur within them.
  #
  # :nodoc:
  module TypeWriter
    extend self

    def type(writer : Writer, type : AST::TypeDefinition) : Nil
      case type
      in AST::DefinedValType then defined_value_type(writer, type)
      in AST::FuncTypeDef
        writer.byte(type.async ? 0x43_u8 : 0x40_u8)
        fields(writer, type.params)
        result(writer, type.result)
      in AST::ResourceTypeDef
        writer.byte(0x3f)
        writer.core.write_value_type(type.rep)
        writer.optional(type.destructor) { |index| writer.u32(index) }
      in AST::ScopeTypeDef
        writer.byte(type.kind.component? ? 0x41_u8 : 0x42_u8)
        writer.vector(type.declarations) { |declaration| declaration(writer, declaration) }
      end
    end

    private def defined_value_type(writer : Writer, type : AST::DefinedValType) : Nil
      case type
      in AST::Primitive
        writer.byte(type)
      in AST::RecordDef
        writer.byte(0x72)
        fields(writer, type.fields)
      in AST::VariantDef
        writer.byte(0x71)
        writer.vector(type.cases) do |item|
          writer.name(item.name)
          optional_type(writer, item.type)
          writer.byte(0x00)
        end
      in AST::ListDef
        writer.byte(type.length ? 0x67_u8 : 0x70_u8)
        value_type(writer, type.element)
        type.length.try { |length| writer.u32(length) }
      in AST::TupleDef
        writer.byte(0x6f)
        writer.vector(type.types) { |item| value_type(writer, item) }
      in AST::FlagsDef
        writer.byte(0x6e)
        writer.vector(type.labels) { |label| writer.name(label) }
      in AST::EnumDef
        writer.byte(0x6d)
        writer.vector(type.labels) { |label| writer.name(label) }
      in AST::OptionDef
        writer.byte(0x6b)
        value_type(writer, type.type)
      in AST::ResultDef
        writer.byte(0x6a)
        optional_type(writer, type.ok)
        optional_type(writer, type.error)
      in AST::OwnDef
        writer.byte(0x69)
        writer.u32(type.resource)
      in AST::BorrowDef
        writer.byte(0x68)
        writer.u32(type.resource)
      in AST::StreamDef
        writer.byte(0x66)
        optional_type(writer, type.element)
      in AST::FutureDef
        writer.byte(0x65)
        optional_type(writer, type.element)
      in AST::MapDef
        writer.byte(0x63)
        value_type(writer, type.key)
        value_type(writer, type.value)
      in AST::UnionDef
        writer.byte(0x62)
        fields(writer, type.cases)
      end
    end

    def value_type(writer : Writer, type : AST::ValType) : Nil
      type.is_a?(AST::Primitive) ? writer.byte(type) : writer.signed(type.to_i64)
    end

    private def optional_type(writer : Writer, type : AST::ValType?) : Nil
      writer.optional(type) { |item| value_type(writer, item) }
    end

    private def fields(writer : Writer, fields : Array(AST::Field)) : Nil
      writer.vector(fields) do |field|
        writer.name(field.name)
        value_type(writer, field.type)
      end
    end

    def result(writer : Writer, type : AST::ValType?) : Nil
      writer.flag(type.nil?)
      type ? value_type(writer, type) : writer.byte(0x00)
    end

    private def declaration(writer : Writer, declaration : AST::Declaration) : Nil
      case declaration
      in AST::CoreTypeDef
        writer.byte(0x00)
        CoreTypeWriter.type(writer, declaration.type)
      in AST::TypeDef
        writer.byte(0x01)
        type(writer, declaration.type)
      in AST::Alias
        writer.byte(0x02)
        alias_definition(writer, declaration)
      in AST::ImportDecl
        writer.byte(0x03)
        extern_name(writer, declaration.name)
        extern_type(writer, declaration.type)
      in AST::ExportDecl
        writer.byte(0x04)
        extern_name(writer, declaration.name)
        extern_type(writer, declaration.type)
      end
    end

    def sort(writer : Writer, sort : AST::Sort | AST::CoreSort) : Nil
      writer.byte(0x00) if sort.is_a?(AST::CoreSort)
      writer.byte(sort)
    end

    def alias_definition(writer : Writer, definition : AST::Alias) : Nil
      sort(writer, definition.sort)
      case definition
      in AST::ExportAlias, AST::CoreExportAlias
        writer.byte(definition.is_a?(AST::ExportAlias) ? 0x00_u8 : 0x01_u8)
        writer.u32(definition.instance)
        writer.name(definition.name)
      in AST::OuterAlias
        writer.byte(0x02)
        writer.u32(definition.count)
        writer.u32(definition.index)
      end
    end

    def extern_name(writer : Writer, name : AST::ExternName) : Nil
      writer.byte(name.attributes? ? 0x02_u8 : 0x00_u8)
      writer.name(name.name)
      return unless name.attributes?
      attributes = { {0x00_u8, name.implements}, {0x01_u8, name.version_suffix}, {0x02_u8, name.external_id} }
      writer.count(attributes.count { |attribute| attribute[1] })
      attributes.each do |kind, text|
        next unless text
        writer.byte(kind)
        writer.name(text)
      end
    end

    def extern_type(writer : Writer, type : AST::ExternType) : Nil
      case type
      in AST::CoreModuleExtern
        writer.byte(0x00)
        writer.byte(AST::CoreSort::Module)
        writer.u32(type.type_index)
      in AST::FuncExtern      then indexed(writer, 0x01, type.type_index)
      in AST::ComponentExtern then indexed(writer, 0x04, type.type_index)
      in AST::InstanceExtern  then indexed(writer, 0x05, type.type_index)
      in AST::TypeExtern
        writer.byte(0x03)
        index = type.bound.index
        index ? indexed(writer, 0x00, index) : writer.byte(0x01)
      in AST::ValueExtern
        writer.byte(0x02)
        if explicit = type.bound.type
          writer.byte(0x01)
          value_type(writer, explicit)
        else
          indexed(writer, 0x00, type.bound.equal_to || 0_u32)
        end
      end
    end

    private def indexed(writer : Writer, leading : UInt8, index : UInt32) : Nil
      writer.byte(leading)
      writer.u32(index)
    end
  end
end
