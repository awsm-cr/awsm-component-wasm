module Awsm::Component::Binary
  # Encodes components. Consecutive definitions of a kind share a section.
  module Encoder
    extend self

    # Encodes a component.
    def encode(component : AST::Component) : Bytes
      writer = Writer.new
      write(writer, component)
      writer.to_slice
    end

    # :ditto:
    def encode(component : AST::Component, io : IO) : Nil
      io.write(encode(component))
    end

    private def write(writer : Writer, component : AST::Component) : Nil
      writer.bytes(PREAMBLE)
      component.definitions.chunk_while { |left, right| section_of(left) == section_of(right) && grouped?(left) }.each do |group|
        writer.byte(section_of(group[0]))
        writer.sized do |section|
          section.count(group.size) if grouped?(group[0])
          group.each { |definition| definition(section, definition) }
        end
      end
    end

    # Whether a section holds any number of such definitions.
    private def grouped?(definition : AST::Definition) : Bool
      case section_of(definition)
      when .custom?, .core_module?, .component?, .start? then false
      else                                                    true
      end
    end

    private def section_of(definition : AST::Definition) : SectionId
      case definition
      in AST::CustomSection                            then SectionId::Custom
      in AST::CoreModule                               then SectionId::CoreModule
      in AST::CoreInstantiate, AST::CoreInlineInstance then SectionId::CoreInstance
      in AST::CoreTypeDef                              then SectionId::CoreType
      in AST::Component                                then SectionId::Component
      in AST::Instantiate, AST::InlineInstance         then SectionId::Instance
      in AST::Alias                                    then SectionId::Alias
      in AST::TypeDef                                  then SectionId::Type
      in AST::CanonLift, AST::CoreFuncCanon            then SectionId::Canon
      in AST::Start                                    then SectionId::Start
      in AST::Import                                   then SectionId::Import
      in AST::Export                                   then SectionId::Export
      in AST::ValueDef                                 then SectionId::Value
      end
    end

    private def definition(writer : Writer, definition : AST::Definition) : Nil
      case definition
      in AST::CustomSection
        writer.name(definition.name)
        writer.bytes(definition.data)
      in AST::CoreModule                    then writer.bytes(definition.bytes)
      in AST::Component                     then write(writer, definition)
      in AST::CoreTypeDef                   then CoreTypeWriter.type(writer, definition.type)
      in AST::Alias                         then TypeWriter.alias_definition(writer, definition)
      in AST::TypeDef                       then TypeWriter.type(writer, definition.type)
      in AST::CanonLift, AST::CoreFuncCanon then CanonWriter.canon(writer, definition)
      in AST::CoreInstantiate
        writer.byte(0x00)
        writer.u32(definition.module_index)
        writer.vector(definition.args) do |arg|
          writer.name(arg.name)
          writer.byte(AST::CoreSort::Instance)
          writer.u32(arg.instance)
        end
      in AST::CoreInlineInstance
        writer.byte(0x01)
        writer.vector(definition.exports) do |export|
          writer.name(export.name)
          writer.byte(export.target.sort)
          writer.u32(export.target.index)
        end
      in AST::Instantiate
        writer.byte(0x00)
        writer.u32(definition.component)
        writer.vector(definition.args) do |arg|
          writer.name(arg.name)
          target(writer, arg.target)
        end
      in AST::InlineInstance
        writer.byte(0x01)
        writer.vector(definition.exports) do |export|
          TypeWriter.extern_name(writer, export.name)
          target(writer, export.target)
        end
      in AST::Start
        writer.u32(definition.func)
        writer.vector(definition.args) { |index| writer.u32(index) }
        writer.u32(definition.results)
      in AST::Import
        TypeWriter.extern_name(writer, definition.name)
        TypeWriter.extern_type(writer, definition.type)
      in AST::Export
        TypeWriter.extern_name(writer, definition.name)
        target(writer, definition.target)
        writer.optional(definition.type) { |type| TypeWriter.extern_type(writer, type) }
      in AST::ValueDef
        TypeWriter.value_type(writer, definition.type)
        writer.sized(definition.encoded)
      end
    end

    private def target(writer : Writer, target : AST::SortIndex) : Nil
      TypeWriter.sort(writer, target.sort)
      writer.u32(target.index)
    end
  end
end
