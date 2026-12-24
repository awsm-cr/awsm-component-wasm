module Awsm::Component::Binary
  # The debug names in a component's custom section `component-name`.
  #
  # ```
  # names = Awsm::Component::Binary::ComponentNames.of(component)
  # names.try(&.name) # => "app"
  # ```
  class ComponentNames
    SECTION = "component-name"

    alias Sort = AST::Sort | AST::CoreSort

    # The name of the component itself.
    property name : String?

    # The names of definitions by sort and index.
    getter items = {} of Sort => Hash(UInt32, String)

    def initialize(@name : String? = nil)
    end

    # Decodes the names of a component. Returns nil if there are none or if the
    # section is malformed, which does not make a component invalid.
    def self.of(component : AST::Component) : self?
      section = component.definitions.find { |definition| definition.is_a?(AST::CustomSection) && definition.name == SECTION }
      decode(section.data) if section.is_a?(AST::CustomSection)
    rescue ::Awsm::Error::ParseError
      nil
    end

    # Decodes the content of a name section. Raises `Awsm::Error::ParseError` if
    # it is malformed.
    def self.decode(data : Bytes) : self
      names = new
      reader = Reader.new(data)
      until reader.eof?
        id = reader.byte
        part = reader.sized
        case id
        when 0
          names.name = part.name
        when 1
          sort = TypeReader.sort(part)
          items = names.items[sort] ||= {} of UInt32 => String
          part.vector { {part.u32, part.name} }.each { |index, name| items[index] = name }
        else part.fail("unknown name subsection #{id}")
        end
        part.fail("unexpected data in name subsection") unless part.eof?
      end
      names
    end

    # Encodes the names as a custom section.
    def to_section : AST::CustomSection
      writer = Writer.new
      @name.try do |name|
        writer.byte(0_u8)
        writer.sized(&.name(name))
      end
      @items.each do |sort, items|
        writer.byte(1_u8)
        writer.sized do |part|
          TypeWriter.sort(part, sort)
          part.vector(items.to_a.sort_by(&.[0])) do |index, name|
            part.u32(index)
            part.name(name)
          end
        end
      end
      AST::CustomSection.new(SECTION, writer.to_slice)
    end
  end
end
