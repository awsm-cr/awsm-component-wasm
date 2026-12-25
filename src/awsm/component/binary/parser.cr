module Awsm::Component::Binary
  # Decodes components.
  #
  # Checks only that the input is well-formed: see `Awsm::Component::Validator`
  # for the rest. Core modules are decoded along with the component.
  module Parser
    extend self

    # Components may be nested this deep.
    MAX_DEPTH = 100

    # Decodes a component. Raises an `Awsm::Error::ParseError` if it is malformed.
    #
    # The result refers to `bytes`, which must not change afterwards.
    def parse(bytes : Bytes) : AST::Component
      component(Reader.new(bytes), 0)
    end

    # :ditto:
    def parse(io : IO) : AST::Component
      parse(io.getb_to_end)
    end

    private def component(reader : Reader, depth : Int32) : AST::Component
      reader.fail("components are nested too deeply") if depth > MAX_DEPTH
      raise ::Awsm::Error::InvalidMagic.new unless reader.bytes(4) == PREAMBLE[0, 4]
      reader.fail("unknown binary version or layer") unless reader.bytes(4) == PREAMBLE[4, 4]
      result = AST::Component.new
      until reader.eof?
        id = reader.enum_byte(SectionId, "section")
        section(id, reader.sized, result, depth)
      end
      result
    end

    private def section(id : SectionId, reader : Reader, into : AST::Component, depth : Int32) : Nil
      case id
      in .custom?      then into << AST::CustomSection.new(reader.name, reader.bytes(reader.remaining))
      in .core_module? then into << core_module(reader)
      in .component?   then into << component(reader, depth + 1)
      in .start?
        into << AST::Start.new(reader.u32, reader.vector { reader.u32 }, reader.u32)
        reader.fail("unexpected content in the component start section") unless reader.eof?
      in .core_instance?, .core_type?, .instance?, .alias?, .type?, .canon?, .import?, .export?, .value?
        count = reader.u32
        count.times { into << definition(id, reader) }
        reader.fail("section size mismatch: unexpected data at the end of the section") unless reader.eof?
      end
    end

    private def definition(id : SectionId, reader : Reader) : AST::Definition
      Work.spend(1)
      case id
      when .core_instance? then core_instance(reader)
      when .core_type?     then AST::CoreTypeDef.new(CoreTypeReader.type(reader))
      when .instance?      then instance(reader)
      when .alias?         then TypeReader.alias_definition(reader)
      when .type?          then AST::TypeDef.new(TypeReader.type(reader))
      when .canon?         then CanonReader.canon(reader)
      when .import?        then AST::Import.new(TypeReader.extern_name(reader), TypeReader.extern_type(reader))
      when .export?        then export(reader)
      else                      value(reader)
      end
    end

    private def core_module(reader : Reader) : AST::CoreModule
      bytes = reader.bytes(reader.remaining)
      AST::CoreModule.new(bytes, ::Awsm::Binary::Parser.parse(bytes))
    end

    private def core_instance(reader : Reader) : AST::CoreInstantiate | AST::CoreInlineInstance
      if reader.flag("core instance")
        exports = reader.vector do
          AST::CoreInlineExport.new(reader.name, AST::CoreSortIndex.new(reader.enum_byte(AST::CoreSort, "core external kind"), reader.u32))
        end
        return AST::CoreInlineInstance.new(exports)
      end
      index = reader.u32
      args = reader.vector do
        name = reader.name
        reader.expect(AST::CoreSort::Instance.value, "core instantiation argument")
        AST::CoreInstantiateArg.new(name, reader.u32)
      end
      AST::CoreInstantiate.new(index, args)
    end

    private def instance(reader : Reader) : AST::Instantiate | AST::InlineInstance
      if reader.flag("component instance")
        return AST::InlineInstance.new(reader.vector { AST::InlineExport.new(TypeReader.extern_name(reader), target(reader)) })
      end
      index = reader.u32
      AST::Instantiate.new(index, reader.vector { AST::InstantiateArg.new(reader.name, target(reader)) })
    end

    private def target(reader : Reader) : AST::SortIndex
      AST::SortIndex.new(TypeReader.sort(reader), reader.u32)
    end

    private def export(reader : Reader) : AST::Export
      AST::Export.new(TypeReader.extern_name(reader), target(reader), reader.optional("optional component export type") { TypeReader.extern_type(reader) })
    end

    private def value(reader : Reader) : AST::ValueDef
      type = TypeReader.value_type(reader)
      AST::ValueDef.new(type, reader.bytes(reader.u32))
    end
  end
end
