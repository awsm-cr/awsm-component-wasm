require "awsm-wasm"

# Binary encoding and decoding primitives for the WebAssembly Component Model.
#
# ```
# writer = Awsm::Component::Binary::ComponentWriter.new
# writer.write_component_preamble
# ```
module Awsm::Component::Binary
  # Binary writer for the WebAssembly Component Model binary format.
  #
  # Extends `Awsm::Binary::Writer` with component-specific encoding helpers.
  # Handles writing the component preamble, section IDs, length-prefixed vectors,
  # value type opcodes, alias kinds, and canonical ABI options.
  #
  # ## Usage
  #
  # ```
  # io = IO::Memory.new
  # writer = Awsm::Component::Binary::ComponentWriter.new(io)
  # writer.write_component_preamble
  # writer.write_component_section_id(Awsm::Component::Binary::ComponentSectionId::Type)
  # writer.write_u32(0_u32)
  # ```
  class ComponentWriter < Awsm::Binary::Writer
    # Component magic number (`0x00 0x61 0x73 0x6D`, identical to core WASM).
    MAGIC_NUMBER = 0x6D736100_u32
    # Pre-standard Component Model binary format version (`0x0d`).
    COMPONENT_VERSION = 0x0d_u32
    # Component binary layer identifier (`0x01` for components vs `0x00` for core modules).
    COMPONENT_LAYER = 0x01_u32

    # Creates a new `ComponentWriter` targeting the given `io` stream.
    def initialize(io : IO)
      super(io)
    end

    # Writes the 12-byte component binary preamble (magic, version, and layer)
    # as three raw little-endian `UInt32` values.
    #
    # Returns `nil`.
    def write_component_preamble : Nil
      # Magic bytes (same as core WASM) - raw little-endian u32
      write_u32_le(MAGIC_NUMBER)

      # Version (0x0d for pre-standard components) - raw little-endian u32
      write_u32_le(COMPONENT_VERSION)

      # Layer (0x01 for components) - raw little-endian u32
      write_u32_le(COMPONENT_LAYER)
    end

    # Writes a single-byte `ComponentSectionId` tag (`id`) to the stream.
    #
    # Returns `nil`.
    def write_component_section_id(id : ComponentSectionId) : Nil
      write_byte(id.value)
    end

    # Writes a length-prefixed vector of `items` to the stream.
    #
    # Encodes `items.size` as an unsigned LEB128 `UInt32`, then yields each
    # element to the given block to encode its payload.
    #
    # Returns `nil`.
    #
    # ```
    # writer.write_vector(["a", "b"]) { |name| writer.write_name(name) }
    # ```
    def write_vector(items : Array(T), &block : T -> Nil) : Nil forall T
      write_u32(items.size.to_u32)
      items.each do |item|
        yield item
      end
    end

    # Writes a single-byte `ComponentValType` `opcode` to the stream.
    #
    # Returns `nil`.
    def write_component_valtype_opcode(opcode : ComponentValType) : Nil
      write_byte(opcode.value)
    end

    # Writes the 1-byte binary encoding for a `ComponentAST::AliasKind` (`kind`).
    #
    # Raises if `kind` is not a recognized alias kind. Returns `nil`.
    def write_alias_kind(kind : ComponentAST::AliasKind) : Nil
      kind_byte = case kind
                  when .core_module?
                    0x00_u8
                  when .core_type?
                    0x01_u8
                  when .type?
                    0x03_u8
                  when .func?
                    0x04_u8
                  when .value?
                    0x05_u8
                  when .component?
                    0x06_u8
                  when .instance?
                    0x07_u8
                  else
                    raise "Unknown alias kind: #{kind}"
                  end
      write_byte(kind_byte)
    end

    # Writes a canonical ABI `option` and its optional trailing `index`.
    #
    # For options that carry an index (`Memory`, `Realloc`, `PostReturn`),
    # encodes `index` (defaulting to `0_u32` when `nil`) as an unsigned LEB128
    # `UInt32` immediately after the option opcode.
    #
    # Raises if `option` is not a recognized canonical option. Returns `nil`.
    def write_canonical_option(option : ComponentAST::CanonicalOption, index : UInt32? = nil) : Nil
      opcode = case option
               when .utf8?
                 0x00_u8
               when .utf16?
                 0x01_u8
               when .compact_utf16?
                 0x02_u8
               when .memory?
                 0x03_u8
               when .realloc?
                 0x04_u8
               when .post_return?
                 0x05_u8
               else
                 raise "Unknown canonical option: #{option}"
               end
      write_byte(opcode)

      # Some options require an index
      if option.memory? || option.realloc? || option.post_return?
        if idx = index
          write_u32(idx)
        else
          # Use 0 as default if no index provided
          write_u32(0_u32)
        end
      end
    end
  end
end
