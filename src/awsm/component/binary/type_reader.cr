require "./core_type_reader"

module Awsm::Component::Binary
  # Decodes type definitions, and what else can occur within them.
  #
  # :nodoc:
  module TypeReader
    extend self

    # Component and instance types may contain each other this deep.
    MAX_DEPTH = 100

    def type(reader : Reader, depth = 0) : AST::TypeDefinition
      reader.fail("type nesting is too deep") if depth > MAX_DEPTH
      case reader.peek
      when 0x40
        reader.byte
        func_type(reader, false)
      when 0x43
        reader.byte
        func_type(reader, true)
      when 0x41
        reader.byte
        AST::ScopeTypeDef.new(:component, reader.vector { component_declaration(reader, depth).as(AST::Declaration) })
      when 0x42
        reader.byte
        AST::ScopeTypeDef.new(:instance, reader.vector { declaration(reader, depth).as(AST::Declaration) })
      when 0x3f
        reader.byte
        rep = reader.core(&.read_value_type)
        AST::ResourceTypeDef.new(rep, reader.optional("resource destructor") { reader.u32 })
      else
        defined_value_type(reader)
      end
    end

    private def defined_value_type(reader : Reader) : AST::DefinedValType
      leading = reader.byte
      if primitive = AST::Primitive.from_value?(leading)
        return primitive
      end
      case leading
      when 0x72 then AST::RecordDef.new(fields(reader))
      when 0x71 then AST::VariantDef.new(reader.vector { variant_case(reader) })
      when 0x70 then AST::ListDef.new(value_type(reader))
      when 0x67 then AST::ListDef.new(value_type(reader), reader.u32)
      when 0x6f then AST::TupleDef.new(reader.vector { value_type(reader).as(AST::ValType) })
      when 0x6e then AST::FlagsDef.new(reader.vector { reader.name })
      when 0x6d then AST::EnumDef.new(reader.vector { reader.name })
      when 0x6b then AST::OptionDef.new(value_type(reader))
      when 0x6a then AST::ResultDef.new(optional_type(reader), optional_type(reader))
      when 0x69 then AST::OwnDef.new(reader.u32)
      when 0x68 then AST::BorrowDef.new(reader.u32)
      when 0x66 then AST::StreamDef.new(optional_type(reader))
      when 0x65 then AST::FutureDef.new(optional_type(reader))
      when 0x63 then AST::MapDef.new(value_type(reader), value_type(reader))
      when 0x62 then AST::UnionDef.new(fields(reader))
      else           reader.fail("invalid leading byte 0x#{leading.to_s(16)} for component defined type")
      end
    end

    def value_type(reader : Reader) : AST::ValType
      if primitive = AST::Primitive.from_value?(reader.peek)
        reader.byte
        return primitive
      end
      index = reader.signed(33)
      reader.fail("invalid component value type") if index < 0
      index.to_u32
    end

    private def optional_type(reader : Reader) : AST::ValType?
      reader.optional("optional component value type") { value_type(reader) }
    end

    private def fields(reader : Reader) : Array(AST::Field)
      reader.vector { AST::Field.new(reader.name, value_type(reader)) }
    end

    private def variant_case(reader : Reader) : AST::Case
      item = AST::Case.new(reader.name, optional_type(reader))
      reader.expect(0x00, "variant case")
      item
    end

    private def func_type(reader : Reader, async : Bool) : AST::FuncTypeDef
      params = fields(reader)
      AST::FuncTypeDef.new(params, result(reader), async)
    end

    # The result of a function, which has none or one.
    def result(reader : Reader) : AST::ValType?
      return value_type(reader) unless reader.flag("component function results")
      reader.expect(0x00, "component function results")
      nil
    end

    private def component_declaration(reader : Reader, depth) : AST::Declaration
      return declaration(reader, depth) unless reader.peek == 0x03
      reader.byte
      AST::ImportDecl.new(extern_name(reader), extern_type(reader))
    end

    private def declaration(reader : Reader, depth) : AST::Declaration
      leading = reader.byte
      case leading
      when 0x00 then AST::CoreTypeDef.new(CoreTypeReader.type(reader))
      when 0x01 then AST::TypeDef.new(type(reader, depth + 1))
      when 0x02 then alias_definition(reader)
      when 0x04 then AST::ExportDecl.new(extern_name(reader), extern_type(reader))
      else           reader.fail("invalid leading byte 0x#{leading.to_s(16)} for component or instance type declaration")
      end
    end

    def sort(reader : Reader) : AST::Sort | AST::CoreSort
      return reader.enum_byte(AST::Sort, "component external kind") unless reader.peek == 0x00
      reader.byte
      reader.enum_byte(AST::CoreSort, "core external kind")
    end

    def alias_definition(reader : Reader) : AST::Alias
      sort = sort(reader)
      kind = reader.byte
      case kind
      when 0x00
        AST::ExportAlias.new(sort, reader.u32, reader.name)
      when 0x01
        reader.fail("invalid sort #{sort.label} for a core export alias") unless sort.is_a?(AST::CoreSort)
        AST::CoreExportAlias.new(sort, reader.u32, reader.name)
      when 0x02
        case sort
        when AST::Sort::Type, AST::Sort::Component, AST::CoreSort::Type, AST::CoreSort::Module
        else reader.fail("invalid sort #{sort.label} for an outer alias")
        end
        AST::OuterAlias.new(sort, reader.u32, reader.u32)
      else
        reader.fail("invalid leading byte 0x#{kind.to_s(16)} for alias")
      end
    end

    def extern_name(reader : Reader) : AST::ExternName
      leading = reader.byte
      name = reader.name
      return AST::ExternName.new(name) if leading <= 0x01
      reader.fail("invalid leading byte 0x#{leading.to_s(16)} for import or export name") unless leading == 0x02
      implements = version_suffix = external_id = nil
      reader.vector do
        kind = reader.byte
        text = reader.name
        previous = case kind
                   when 0x00 then implements.tap { implements = text }
                   when 0x01 then version_suffix.tap { version_suffix = text }
                   when 0x02 then external_id.tap { external_id = text }
                   else           reader.fail("invalid leading byte 0x#{kind.to_s(16)} for name attribute")
                   end
        reader.fail("duplicate name attribute") if previous
        nil
      end
      AST::ExternName.new(name, implements, version_suffix, external_id)
    end

    def extern_type(reader : Reader) : AST::ExternType
      leading = reader.byte
      case leading
      when 0x00
        reader.expect(0x11, "core module type")
        AST::CoreModuleExtern.new(reader.u32)
      when 0x01 then AST::FuncExtern.new(reader.u32)
      when 0x02 then AST::ValueExtern.new(value_bound(reader))
      when 0x03 then AST::TypeExtern.new(AST::TypeBound.new(reader.flag("type bound") ? nil : reader.u32))
      when 0x04 then AST::ComponentExtern.new(reader.u32)
      when 0x05 then AST::InstanceExtern.new(reader.u32)
      else           reader.fail("invalid leading byte 0x#{leading.to_s(16)} for component external type")
      end
    end

    private def value_bound(reader : Reader) : AST::ValueBound
      if reader.flag("value bound")
        AST::ValueBound.new(nil, value_type(reader))
      else
        AST::ValueBound.new(reader.u32, nil)
      end
    end
  end
end
