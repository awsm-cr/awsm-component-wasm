# Binary format reader, writer, parser, and encoder for the WebAssembly
# Component Model.
#
# Provides low-level binary primitives (`ComponentReader`, `ComponentWriter`),
# value type codecs (`TypeDecoder`, `TypeEncoder`), and full component
# binary serialization (`Parser`, `Encoder`).
#
# ```
# component = ComponentAST::Component.new
# bytes = Awsm::Component::Binary::Encoder.encode(component)
# parsed = Awsm::Component::Binary::Parser.new(bytes).parse
# ```
module Awsm::Component::Binary
  # Binary reader for the WebAssembly Component Model binary format.
  #
  # Extends `Awsm::Binary::Reader` with component-specific functionality.
  # The component binary format uses the same basic encoding as core WebAssembly
  # (LEB128 integers, UTF-8 strings) but with a distinct preamble and section structure.
  #
  # ## Component Binary Format
  #
  # A component binary starts with:
  # - **Magic number**: `0x00 0x61 0x73 0x6D` (same as core WASM: `"\0asm"`)
  # - **Version**: `0x0d 0x00 0x00 0x00` (13 in little-endian, pre-standard)
  # - **Layer**: `0x01 0x00 0x00 0x00` (1 for component, 0 for core module)
  #
  # After the preamble comes a series of sections, each with:
  # - Section ID (1 byte)
  # - Section size (`u32` LEB128)
  # - Section payload (`size` bytes)
  #
  # ## Usage
  #
  # ```
  # bytes = File.read("component.wasm").to_slice
  # reader = Awsm::Component::Binary::ComponentReader.new(bytes)
  # reader.validate_component_preamble # Raises if invalid
  # section_id = reader.read_component_section_id
  # ```
  class ComponentReader < Awsm::Binary::Reader
    # Component magic number (`0x00 0x61 0x73 0x6D`, identical to core WASM).
    MAGIC_NUMBER = 0x6D736100_u32
    # Pre-standard Component Model binary format version (`0x0d`).
    COMPONENT_VERSION = 0x0d_u32
    # Component binary layer identifier (`0x01` for components vs `0x00` for core modules).
    COMPONENT_LAYER = 0x01_u32

    # Creates a new `ComponentReader` over the given raw `bytes`.
    #
    # Wraps `bytes` in an `IO::Memory` stream and initializes the underlying
    # `Awsm::Binary::Reader`.
    def initialize(bytes : Bytes)
      super(IO::Memory.new(bytes))
    end

    # Validates the 12-byte component binary preamble (magic, version, and layer).
    #
    # Reads three little-endian `UInt32` values from the stream and verifies
    # they match `MAGIC_NUMBER`, `COMPONENT_VERSION`, and `COMPONENT_LAYER`.
    #
    # Raises `Awsm::Error::InvalidMagic` if the magic number is invalid, or
    # `ComponentError` if the version or layer does not match. Returns `nil`.
    def validate_component_preamble : Nil
      # Magic bytes (same as core WASM) - raw little-endian u32
      magic = read_u32_le
      if magic != MAGIC_NUMBER
        raise Awsm::Error::InvalidMagic.new
      end

      # Version (0x0d for pre-standard components) - raw little-endian u32
      version = read_u32_le
      if version != COMPONENT_VERSION
        raise ComponentError.new("Unsupported component version: 0x#{version.to_s(16)}, expected 0x#{COMPONENT_VERSION.to_s(16)}")
      end

      # Layer (0x01 for components) - raw little-endian u32
      layer = read_u32_le
      if layer != COMPONENT_LAYER
        raise ComponentError.new("Expected component layer 0x#{COMPONENT_LAYER.to_s(16)}, got 0x#{layer.to_s(16)}")
      end
    end

    # Reads a single byte and converts it into a `ComponentSectionId`.
    #
    # Returns the decoded `ComponentSectionId`. Raises `ArgumentError` if the
    # byte does not correspond to a known section ID.
    def read_component_section_id : ComponentSectionId
      id = read_byte
      ComponentSectionId.from_value(id)
    end

    # Reads a length-prefixed vector of elements using the given block.
    #
    # First reads an unsigned LEB128 `UInt32` element count, then invokes the
    # block that many times to decode each element.
    #
    # Returns an `Array(T)` containing the decoded elements.
    #
    # ```
    # names = reader.read_vec { reader.read_name }
    # ```
    def read_vec(& : -> T) : Array(T) forall T
      count = read_u32
      Array(T).new(count.to_i32) do
        yield
      end
    end
  end

  # Section identifiers for the WebAssembly Component Model binary format.
  #
  # Each section has a unique 1-byte ID that precedes its LEB128 size and payload.
  # Sections may appear in any order, and most section types may appear multiple
  # times (except for start sections).
  #
  # ## Section Order
  #
  # While sections can appear in any order, there are dependencies:
  # - Type definitions must come before items that reference them
  # - Imports must be resolved before instantiation
  # - Canonicals reference both types and core functions
  #
  # ## Usage
  #
  # ```
  # section_id = Awsm::Component::Binary::ComponentSectionId::Type
  # section_id.value                                                      # => 7_u8
  # Awsm::Component::Binary::ComponentSectionId.from_value(10_u8).import? # => true
  # ```
  # :nodoc:
  enum ComponentSectionId : UInt8
    Custom       =  0 # Custom metadata
    CoreModule   =  1 # Core WASM modules
    CoreInstance =  2 # Core module instances
    CoreType     =  3 # Core module types
    Component    =  4 # Nested components
    Instance     =  5 # Component instances
    Alias        =  6 # Outer scope references
    Type         =  7 # Component types
    Canonical    =  8 # Canonical ABI adapters
    Start        =  9 # Start function
    Import       = 10 # Imports
    Export       = 11 # Exports
    Value        = 12 # Data values (gated feature)
  end
end
